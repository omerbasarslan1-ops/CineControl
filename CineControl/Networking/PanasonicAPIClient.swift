import UIKit

/// Panasonic LUMIX GH / S series HTTP CGI client (default 192.168.54.1/cam.cgi).
/// Compatible with iOS 12.0–26.
final class PanasonicAPIClient: CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.54.1"
    var port: Int = 80

    private let session: URLSession
    private var state = CameraExposureState()

    private var baseURL: String {
        return port == 80 ? "http://\(host)/cam.cgi" : "http://\(host):\(port)/cam.cgi"
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.0
        session = URLSession(configuration: cfg)
        state.brand = .panasonic
        state.modelName = CameraBrand.panasonic.defaultModel
        state.codec = CameraBrand.panasonic.defaultCodec
    }

    func connect() {
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateStatus("LUMIX Connecting…", isConnected: false)
        }
        sendCGI("mode=camcmd&value=recmode") { [weak self] text in
            guard let self = self else { return }
            if text != nil {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("LUMIX Wi-Fi", isConnected: true)
                    self.delegate?.transportDidUpdateState(self.state)
                }
                self.sendCGI("mode=startstream&value=49199") { _ in }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Unreachable", isConnected: false)
                    self.delegate?.transportDidFailWithError("Could not reach Panasonic LUMIX at \(self.baseURL). Join the camera's Wi-Fi network.")
                }
            }
        }
    }

    func stop() {
        sendCGI("mode=stopstream") { _ in }
    }

    func toggleRecording() {
        let cmd = state.isRecording ? "video_recstop" : "video_recstart"
        sendCGI("mode=camcmd&value=\(cmd)") { [weak self] text in
            guard let self = self else { return }
            if text != nil {
                self.state.isRecording.toggle()
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidFailWithError("LUMIX record command rejected. Check Movie mode.")
                }
            }
        }
    }

    func setParameter(path: String, value: String) {
        let cgiType: String
        switch path {
        case "iso": cgiType = "iso"
        case "tv": cgiType = "shtrspeed"
        case "av": cgiType = "focal"
        case "wb": cgiType = "whitebalance"
        default: return
        }
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        sendCGI("mode=setsetting&type=\(cgiType)&value=\(encoded)") { [weak self] text in
            guard let self = self, text != nil else { return }
            switch path {
            case "iso": self.state.iso = value
            case "tv": self.state.shutterSpeed = value
            case "av": self.state.aperture = value
            case "wb": self.state.whiteBalance = value
            default: break
            }
            DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
        }
    }

    private func sendCGI(_ query: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "\(baseURL)?\(query)") else {
            completion(nil)
            return
        }
        session.dataTask(with: url) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data = data,
                  let text = String(data: data, encoding: .utf8) else {
                completion(nil)
                return
            }
            completion(text)
        }.resume()
    }
}
