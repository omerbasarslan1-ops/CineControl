import UIKit
import AVFoundation

#if canImport(ImageCaptureCore)
import ImageCaptureCore
#endif

protocol USBCameraClientDelegate: AnyObject {
    func usbDidUpdateStatus(_ status: String, isConnected: Bool)
    func usbDidReceiveFrame(_ image: UIImage)
    func usbDidUpdateState(_ state: CameraExposureState)
    func usbDidFailWithError(_ message: String)
}

/// Unified USB-C / Lightning-USB Camera Client (v5.2 — iOS 12.5.8 safe).
/// ImageCaptureCore conformances live in a separate @available(iOS 13.0, *) bridge class
/// so USBCameraClient has zero ImageCaptureCore protocol metadata on iPad mini 2 (iOS 12.5.8).
final class USBCameraClient: NSObject {

    weak var delegate: USBCameraClientDelegate?

    static var isSupportedOnDevice: Bool {
        if #available(iOS 13.0, *) {
            #if canImport(ImageCaptureCore)
            return true
            #else
            return false
            #endif
        }
        return false
    }

    static var isUVCSupportedOnDevice: Bool {
        if #available(iOS 17.0, *) { return true }
        return false
    }

    private var _bridge: AnyObject?
    private var isStreamingPTP = false
    private var ptpTransaction: UInt32 = 0
    private var lastKeepOnTime = Date()
    private var state = CameraExposureState()
    private let ptpQueue = DispatchQueue(label: "com.cinecontrol.usb.ptp", qos: .userInitiated)

    // External UVC capture session (iOS 17+)
    private var captureSession: AVCaptureSession?
    private let videoQueue = DispatchQueue(label: "com.cinecontrol.usb.uvc", qos: .userInteractive)
    private let ciContext = CIContext(options: nil)

    func startScanning(for brand: CameraBrand = .canon) {
        stop()
        state.brand = brand
        state.modelName = brand.defaultModel
        state.codec = brand.defaultCodec

        guard #available(iOS 13.0, *) else {
            delegate?.usbDidUpdateStatus("USB needs iOS 13+", isConnected: false)
            delegate?.usbDidFailWithError(
                "iOS 12.5.8 does not include ImageCaptureCore USB PTP or UVC APIs. Use Wi-Fi (PTP/IP 15740) or Bluetooth (BLE) on iPad mini 2."
            )
            return
        }

        // First try external UVC capture card / UVC camera on iOS 17+
        if startUVCCaptureIfAvailable() {
            return
        }

        // Otherwise scan for native PTP USB camera (Canon / Sony / Fuji / Panasonic)
        #if canImport(ImageCaptureCore)
        let bridge = USBPTPBridge(owner: self)
        _bridge = bridge
        bridge.start()
        delegate?.usbDidUpdateStatus("USB-C Scanning…", isConnected: false)
        #endif
    }

    func stop() {
        isStreamingPTP = false
        captureSession?.stopRunning()
        captureSession = nil
        #if canImport(ImageCaptureCore)
        if #available(iOS 13.0, *), let bridge = _bridge as? USBPTPBridge {
            bridge.stop()
        }
        #endif
        _bridge = nil
    }

    // MARK: - USB-C Controls (Canon EOS PTP over USB)

    func toggleRecording() {
        let start = !state.isRecording
        guard #available(iOS 13.0, *) else { return }
        let recVal: UInt32 = start ? 4 : 0
        sendCanonSetProp(code: 0xD1B8, value: recVal) { [weak self] ok in
            guard let self = self else { return }
            if ok {
                self.state.isRecording = start
                DispatchQueue.main.async { self.delegate?.usbDidUpdateState(self.state) }
            } else {
                // Still toggle local tally when using passive UVC capture card
                if self.captureSession != nil {
                    self.state.isRecording = start
                    DispatchQueue.main.async { self.delegate?.usbDidUpdateState(self.state) }
                } else {
                    DispatchQueue.main.async {
                        self.delegate?.usbDidFailWithError("USB record command rejected. Ensure EOS camera is in Movie mode.")
                    }
                }
            }
        }
    }

    func takePhoto() {
        guard #available(iOS 13.0, *) else { return }
        sendPTPCommand(buildPTPPacket(opcode: 0x9128, params: [1, 0])) { [weak self] _, _ in
            self?.sendPTPCommand(self?.buildPTPPacket(opcode: 0x9128, params: [2, 0]) ?? Data()) { [weak self] _, _ in
                self?.sendPTPCommand(self?.buildPTPPacket(opcode: 0x9129, params: [2]) ?? Data()) { [weak self] _, _ in
                    self?.sendPTPCommand(self?.buildPTPPacket(opcode: 0x9129, params: [1]) ?? Data()) { _, _ in }
                }
            }
        }
    }

    func focus(step: Int) {
        guard #available(iOS 13.0, *) else { return }
        let size = UInt32(min(max(abs(step), 1), 3))
        let param: UInt32 = step < 0 ? size : (0x8000 | size)
        sendPTPCommand(buildPTPPacket(opcode: 0x9155, params: [param])) { _, _ in }
    }

    func triggerAF() {
        guard #available(iOS 13.0, *) else { return }
        let startAF = buildPTPPacket(opcode: 0x9154, params: [])
        let stopAF = buildPTPPacket(opcode: 0x9160, params: [])
        sendPTPCommand(startAF) { [weak self] _, _ in
            self?.ptpQueue.asyncAfter(deadline: .now() + 0.65) {
                self?.sendPTPCommand(stopAF) { _, _ in }
            }
        }
    }

    func sendPTPCommand(_ commandBytes: Data, outData: Data? = nil, completion: @escaping (Data?, Error?) -> Void) {
        #if canImport(ImageCaptureCore)
        if #available(iOS 13.0, *), let bridge = _bridge as? USBPTPBridge {
            bridge.sendPTPCommand(commandBytes, outData: outData, completion: completion)
            return
        }
        #endif
        completion(nil, NSError(domain: "CineControl.USB", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "USB PTP camera session not active."
        ]))
    }

    fileprivate static func isPTPResponseContainer(_ d: Data) -> Bool {
        guard d.count >= 12 && d.count <= 32 else { return false }
        let i0 = d.startIndex
        let len = UInt32(d[i0]) | (UInt32(d[i0+1]) << 8) | (UInt32(d[i0+2]) << 16) | (UInt32(d[i0+3]) << 24)
        let type = UInt16(d[i0+4]) | (UInt16(d[i0+5]) << 8)
        return type == 3 && Int(len) == d.count
    }

    // MARK: - Bridge Callbacks

    fileprivate func bridgeDidConnectCamera(name: String) {
        DispatchQueue.main.async {
            self.state.modelName = name
            self.delegate?.usbDidUpdateStatus("USB: \(name)", isConnected: true)
            self.delegate?.usbDidUpdateState(self.state)
        }
    }

    fileprivate func bridgeDidDisconnectCamera() {
        isStreamingPTP = false
        DispatchQueue.main.async {
            self.delegate?.usbDidUpdateStatus("USB Disconnected", isConnected: false)
        }
    }

    fileprivate func bridgeDidOpenSession(name: String, error: Error?) {
        if let error = error {
            DispatchQueue.main.async {
                self.delegate?.usbDidFailWithError("USB session error: \(error.localizedDescription)")
            }
        } else {
            DispatchQueue.main.async {
                self.delegate?.usbDidUpdateStatus("USB Ready (\(name))", isConnected: true)
            }
            if state.brand == .canon {
                startCanonUSBLiveView()
            }
        }
    }

    fileprivate func bridgeDidCloseSession() {
        isStreamingPTP = false
        DispatchQueue.main.async {
            self.delegate?.usbDidUpdateStatus("USB Closed", isConnected: false)
        }
    }

    // MARK: - Canon USB Live View Loop (0x9114 -> 0x9115 -> 0xD1B0 -> 0x9153)

    private func startCanonUSBLiveView() {
        let remoteMode = buildPTPPacket(opcode: 0x9114, params: [1])
        let eventMode = buildPTPPacket(opcode: 0x9115, params: [1])
        lastKeepOnTime = Date()
        sendPTPCommand(remoteMode) { [weak self] _, _ in
            guard let self = self else { return }
            self.sendPTPCommand(eventMode) { [weak self] _, _ in
                guard let self = self else { return }
                self.sendCanonSetProp(code: 0xD1B0, value: 0x02) { [weak self] _ in
                    guard let self = self else { return }
                    self.isStreamingPTP = true
                    self.pollNextUSBFrame()
                }
            }
        }
    }

    private func pollNextUSBFrame() {
        guard isStreamingPTP else { return }
        if Date().timeIntervalSince(lastKeepOnTime) > 20.0 {
            lastKeepOnTime = Date()
            sendPTPCommand(buildPTPPacket(opcode: 0x911D, params: [])) { _, _ in }
        }
        let vfCmd = buildPTPPacket(opcode: 0x9153, params: [0x00200000, 0x00, 0x00])
        sendPTPCommand(vfCmd) { [weak self] data, _ in
            guard let self = self, self.isStreamingPTP else { return }
            var delay: TimeInterval = 0.08
            if let data = data,
               let start = data.range(of: Data([0xFF, 0xD8, 0xFF])),
               let end = data.range(of: Data([0xFF, 0xD9]), options: .backwards),
               end.upperBound > start.lowerBound {
                let jpeg = data.subdata(in: start.lowerBound..<end.upperBound)
                if let img = UIImage(data: jpeg) {
                    delay = 0.02
                    DispatchQueue.main.async {
                        self.delegate?.usbDidReceiveFrame(img)
                    }
                }
            }
            self.ptpQueue.asyncAfter(deadline: .now() + delay) {
                self.pollNextUSBFrame()
            }
        }
    }

    private func sendCanonSetProp(code: UInt32, value: UInt32, completion: @escaping (Bool) -> Void) {
        let cmd = buildPTPPacket(opcode: 0x9110, params: [])
        var out = Data()
        for v: UInt32 in [12, code, value] {
            var le = v.littleEndian
            Swift.withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        sendPTPCommand(cmd, outData: out) { _, error in
            completion(error == nil)
        }
    }

    private func buildPTPPacket(opcode: UInt16, params: [UInt32]) -> Data {
        ptpTransaction &+= 1
        var data = Data()
        var lenLE = UInt32(12 + 4 * params.count).littleEndian
        var typeLE = UInt16(1).littleEndian
        var opLE = opcode.littleEndian
        var txLE = ptpTransaction.littleEndian
        Swift.withUnsafeBytes(of: &lenLE) { data.append(contentsOf: $0) }
        Swift.withUnsafeBytes(of: &typeLE) { data.append(contentsOf: $0) }
        Swift.withUnsafeBytes(of: &opLE) { data.append(contentsOf: $0) }
        Swift.withUnsafeBytes(of: &txLE) { data.append(contentsOf: $0) }
        for p in params {
            var le = p.littleEndian
            Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    // MARK: - External UVC / HDMI-to-USB-C Capture (iOS 17+)

    private func startUVCCaptureIfAvailable() -> Bool {
        if #available(iOS 17.0, *) {
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.external],
                mediaType: .video,
                position: .unspecified
            )
            guard let extDevice = discovery.devices.first else { return false }

            let session = AVCaptureSession()
            session.beginConfiguration()
            session.sessionPreset = .hd1280x720
            guard let input = try? AVCaptureDeviceInput(device: extDevice),
                  session.canAddInput(input) else {
                session.commitConfiguration()
                return false
            }
            session.addInput(input)

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                return false
            }
            session.addOutput(output)
            session.commitConfiguration()

            captureSession = session
            DispatchQueue.global(qos: .userInitiated).async {
                session.startRunning()
            }
            state.modelName = extDevice.localizedName
            delegate?.usbDidUpdateStatus("UVC: \(extDevice.localizedName)", isConnected: true)
            delegate?.usbDidUpdateState(state)
            return true
        }
        return false
    }
}

extension USBCameraClient: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pb)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        let uiImage = UIImage(cgImage: cgImage)
        DispatchQueue.main.async {
            self.delegate?.usbDidReceiveFrame(uiImage)
        }
    }
}

#if canImport(ImageCaptureCore)
@available(iOS 13.0, *)
private final class USBPTPBridge: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate {

    private weak var owner: USBCameraClient?
    private var browser: ICDeviceBrowser?
    private var activeCamera: ICCameraDevice?

    init(owner: USBCameraClient) {
        self.owner = owner
        super.init()
    }

    func start() {
        let browser = ICDeviceBrowser()
        browser.delegate = self
        if #available(iOS 15.2, *) {
            let rawMask = ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue
            if let mask = ICDeviceTypeMask(rawValue: rawMask) {
                browser.browsedDeviceTypeMask = mask
            }
        }
        self.browser = browser
        browser.start()
    }

    func stop() {
        browser?.stop()
        browser = nil
        activeCamera = nil
    }

    func sendPTPCommand(_ commandBytes: Data, outData: Data?, completion: @escaping (Data?, Error?) -> Void) {
        guard let camera = activeCamera else {
            completion(nil, NSError(domain: "CineControl.USB", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "USB PTP camera session not active."
            ]))
            return
        }
        camera.requestSendPTPCommand(commandBytes, outData: outData) { first, second, error in
            let a = first ?? Data()
            let b = second ?? Data()
            let payload = USBCameraClient.isPTPResponseContainer(a) ? b : a
            DispatchQueue.main.async {
                completion(payload.isEmpty ? (first ?? second) : payload, error)
            }
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        activeCamera = camera
        camera.delegate = self
        owner?.bridgeDidConnectCamera(name: camera.name ?? "USB Camera")
        camera.requestOpenSession()
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        if activeCamera == device {
            activeCamera = nil
            owner?.bridgeDidDisconnectCamera()
        }
    }

    func didRemove(_ device: ICDevice) {}

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        owner?.bridgeDidOpenSession(name: device.name ?? "Camera", error: error)
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        owner?.bridgeDidCloseSession()
    }

    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable : Any]?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}
#endif
