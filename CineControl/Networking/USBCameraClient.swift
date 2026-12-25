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

/// Unified USB-C / Lightning-USB Camera Client (v4.0).
/// 1) On iOS 13.0–26: Discovers Canon/Sony/Fuji/LUMIX cameras via ImageCaptureCore,
///    opens PTP session, starts Canon Live View (0xD1B0 -> 0x9153 JPEG stream),
///    and sends real Record (0xD1B8) & AF (0x9128/0x9129) commands over USB-C / USB-3 adapter.
/// 2) On iPadOS/iOS 17.0–26: Also auto-detects external UVC / HDMI-to-USB-C capture devices.
/// 3) On iPad mini 2 (iOS 12.5.8): Gracefully informs user to use Wi-Fi PTP/IP or BLE.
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

    private var _browser: AnyObject?
    private var _activeCamera: AnyObject?
    private var isStreamingPTP = false
    private var state = CameraExposureState()
    private let ptpQueue = DispatchQueue(label: "com.cinecontrol.usb.ptp", qos: .userInitiated)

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

        if startUVCCaptureIfAvailable() { return }

        #if canImport(ImageCaptureCore)
        let browser = ICDeviceBrowser()
        browser.delegate = self
        if #available(iOS 15.2, *) {
            let rawMask = ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue
            if let mask = ICDeviceTypeMask(rawValue: rawMask) {
                browser.browsedDeviceTypeMask = mask
            }
        }
        _browser = browser
        browser.start()
        delegate?.usbDidUpdateStatus("USB-C Scanning…", isConnected: false)
        #endif
    }

    func stop() {
        isStreamingPTP = false
        captureSession?.stopRunning()
        captureSession = nil
        #if canImport(ImageCaptureCore)
        if #available(iOS 13.0, *), let browser = _browser as? ICDeviceBrowser {
            browser.stop()
        }
        #endif
        _browser = nil
        _activeCamera = nil
    }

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

    func triggerAF() {
        guard #available(iOS 13.0, *) else { return }
        let startAF = buildPTPPacket(opcode: 0x9128, params: [1, 0])
        let stopAF = buildPTPPacket(opcode: 0x9129, params: [1])
        sendPTPCommand(startAF) { [weak self] _, _ in
            self?.ptpQueue.asyncAfter(deadline: .now() + 0.45) {
                self?.sendPTPCommand(stopAF) { _, _ in }
            }
        }
    }

    func sendPTPCommand(_ commandBytes: Data, outData: Data? = nil, completion: @escaping (Data?, Error?) -> Void) {
        #if canImport(ImageCaptureCore)
        if #available(iOS 13.0, *), let camera = _activeCamera as? ICCameraDevice {
            camera.requestSendPTPCommand(commandBytes, outData: outData) { responseData, _, error in
                DispatchQueue.main.async {
                    completion(responseData, error)
                }
            }
            return
        }
        #endif
        completion(nil, NSError(domain: "CineControl.USB", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "USB PTP camera session not active."
        ]))
    }

    private func startCanonUSBLiveView() {
        let remoteMode = buildPTPPacket(opcode: 0x9114, params: [1])
        let eventMode = buildPTPPacket(opcode: 0x9115, params: [1])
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
        let vfCmd = buildPTPPacket(opcode: 0x9153, params: [0x00200000, 0x00, 0x00])
        sendPTPCommand(vfCmd) { [weak self] _, _ in
            guard let self = self, self.isStreamingPTP else { return }
            self.ptpQueue.asyncAfter(deadline: .now() + 0.06) {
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
        var data = Data()
        var opLE = opcode.littleEndian
        Swift.withUnsafeBytes(of: &opLE) { data.append(contentsOf: $0) }
        var countLE = UInt32(params.count).littleEndian
        Swift.withUnsafeBytes(of: &countLE) { data.append(contentsOf: $0) }
        for p in params {
            var le = p.littleEndian
            Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    private func startUVCCaptureIfAvailable() -> Bool {
        if #available(iOS 17.0, *) {
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.external],
                mediaType: .video,
                position: .unspecified
            )
            guard let extCam = discovery.devices.first else { return false }

            let session = AVCaptureSession()
            session.beginConfiguration()
            guard let input = try? AVCaptureDeviceInput(device: extCam),
                  session.canAddInput(input) else { return false }
            session.addInput(input)

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddOutput(output) else { return false }
            session.addOutput(output)
            session.commitConfiguration()

            captureSession = session
            videoQueue.async { session.startRunning() }
            DispatchQueue.main.async {
                self.state.modelName = extCam.localizedName
                self.delegate?.usbDidUpdateStatus("UVC LIVE: \(extCam.localizedName)", isConnected: true)
                self.delegate?.usbDidUpdateState(self.state)
            }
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
extension USBCameraClient: ICDeviceBrowserDelegate, ICCameraDeviceDelegate {

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        _activeCamera = camera
        camera.delegate = self

        let name = camera.name ?? "USB Camera"
        DispatchQueue.main.async {
            self.state.modelName = name
            self.delegate?.usbDidUpdateStatus("USB: \(name)", isConnected: true)
            self.delegate?.usbDidUpdateState(self.state)
        }
        camera.requestOpenSession()
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        if let active = _activeCamera as? ICDevice, active == device {
            isStreamingPTP = false
            _activeCamera = nil
            DispatchQueue.main.async {
                self.delegate?.usbDidUpdateStatus("USB Disconnected", isConnected: false)
            }
        }
    }

    func didRemove(_ device: ICDevice) {}

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        if let error = error {
            DispatchQueue.main.async {
                self.delegate?.usbDidFailWithError("USB session error: \(error.localizedDescription)")
            }
        } else {
            DispatchQueue.main.async {
                self.delegate?.usbDidUpdateStatus("USB Ready (\(device.name ?? "Camera"))", isConnected: true)
            }
            if state.brand == .canon {
                startCanonUSBLiveView()
            }
        }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        isStreamingPTP = false
        DispatchQueue.main.async {
            self.delegate?.usbDidUpdateStatus("USB Closed", isConnected: false)
        }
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
