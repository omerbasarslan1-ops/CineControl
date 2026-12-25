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
    func triggerAF()
    func setParameter(path: String, value: String)
}

extension CameraTransportProtocol {
    func triggerAF() {}
}
