import UIKit

#if canImport(ImageCaptureCore)
import ImageCaptureCore
#endif

protocol USBCameraClientDelegate: AnyObject {
    func usbDidUpdateStatus(_ status: String, isConnected: Bool)
    func usbDidFailWithError(_ message: String)
}

/// Unified USB PTP camera transport via Apple's ImageCaptureCore (iOS 13.0+ to iOS 26).
/// Supports Canon, Sony, Fujifilm, and Panasonic USB discovery.
/// Safely reports unavailable on iPad mini 2 running iOS 12.5.8.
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

    private var _browser: AnyObject?
    private var _activeCamera: AnyObject?

    func startScanning() {
        guard #available(iOS 13.0, *) else {
            delegate?.usbDidUpdateStatus("USB needs iOS 13+", isConnected: false)
            delegate?.usbDidFailWithError(
                "iOS 12.5.8 does not include ImageCaptureCore USB PTP APIs. Use Wi-Fi or Bluetooth (BLE) on iPad mini 2."
            )
            return
        }

        #if canImport(ImageCaptureCore)
        let browser = ICDeviceBrowser()
        browser.delegate = self
        if #available(iOS 15.2, *) {
            browser.browsedDeviceTypeMask = [.camera, .local]
        } else {
            browser.browsedDeviceTypeMask = .camera
        }
        _browser = browser
        browser.start()
        delegate?.usbDidUpdateStatus("Scanning USB…", isConnected: false)
        #endif
    }

    func stop() {
        #if canImport(ImageCaptureCore)
        if #available(iOS 13.0, *), let browser = _browser as? ICDeviceBrowser {
            browser.stop()
        }
        #endif
        _browser = nil
        _activeCamera = nil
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
            self.delegate?.usbDidUpdateStatus("USB: \(name)", isConnected: true)
        }

        if #available(iOS 14.0, *) {
            camera.requestControlAuthorization { status in
                if status == .authorized {
                    camera.requestOpenSession()
                }
            }
        } else {
            camera.requestOpenSession()
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        if let active = _activeCamera as? ICDevice, active == device {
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
        }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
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
