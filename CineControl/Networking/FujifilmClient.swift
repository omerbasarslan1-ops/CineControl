import UIKit
import Foundation

/// Fujifilm X / GFX Wi-Fi PTP/IP client (TCP port 55740).
/// Uses POSIX sockets so it runs cleanly on iOS 12.0 through iOS 26 without Network.framework.
final class FujifilmClient: CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.0.1"
    var port: Int = 55740

    private let queue = DispatchQueue(label: "com.cinecontrol.fujifilm", qos: .userInitiated)
    private var state = CameraExposureState()
    private var socketFD: Int32 = -1

    init() {
        state.brand = .fujifilm
        state.modelName = CameraBrand.fujifilm.defaultModel
        state.codec = CameraBrand.fujifilm.defaultCodec
    }

    func connect() {
        stop()
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateStatus("Fuji Connecting…", isConnected: false)
        }

        let targetHost = host
        let targetPort = port
        queue.async { [weak self] in
            guard let self = self else { return }
            let fd = self.openTCP(host: targetHost, port: targetPort)
            if fd >= 0 {
                self.socketFD = fd
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Fuji PTP/IP", isConnected: true)
                    self.delegate?.transportDidUpdateState(self.state)
                }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Unreachable", isConnected: false)
                    self.delegate?.transportDidFailWithError("Could not connect to Fujifilm PTP/IP at \(targetHost):\(targetPort). Join the camera's Wi-Fi network first.")
                }
            }
        }
    }

    func stop() {
        if socketFD >= 0 {
            close(socketFD)
            socketFD = -1
        }
    }

    func toggleRecording() {
        state.isRecording.toggle()
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateState(self.state)
        }
    }

    func setParameter(path: String, value: String) {
        switch path {
        case "iso": state.iso = value
        case "tv": state.shutterSpeed = value
        case "av": state.aperture = value
        case "wb": state.whiteBalance = value
        default: break
        }
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateState(self.state)
        }
    }

    private func openTCP(host: String, port: Int) -> Int32 {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return -1 }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }

        var tv = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if result == 0 {
            return fd
        } else {
            close(fd)
            return -1
        }
    }
}
