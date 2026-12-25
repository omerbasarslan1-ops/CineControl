import UIKit

protocol CameraTransportDelegate: AnyObject {
    func transportDidUpdateStatus(_ status: String, isConnected: Bool)
    func transportDidReceiveFrame(_ image: UIImage)
    func transportDidUpdateState(_ state: CameraExposureState)
    func transportDidFailWithError(_ message: String)
}

protocol CameraTransportProtocol: AnyObject {
    var delegate: CameraTransportDelegate? { get set }
    var host: String { get set }
    var port: Int { get set }
    var autoReconnect: Bool { get set }
    func connect()
    func stop()
    func toggleRecording()
    func takePhoto()
    func triggerAF()
    /// Negative = focus nearer, positive = focus farther (magnitude 1...3).
    func focus(step: Int)
    func setParameter(path: String, value: String)
}

extension CameraTransportProtocol {
    func takePhoto() {}
    func triggerAF() {}
    func focus(step: Int) {}
}
