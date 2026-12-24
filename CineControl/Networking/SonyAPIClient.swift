import UIKit

/// Sony Alpha / FX / ZV Camera Remote API (JSON-RPC over HTTP, default 192.168.122.1:8080).
/// Compatible with iOS 12.0–26.
final class SonyAPIClient: CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.122.1"
    var port: Int = 8080

    private let session: URLSession
    private var state = CameraExposureState()
    private var requestId = 1

    private var endpointURL: URL? {
        return URL(string: "http://\(host):\(port)/sony/camera")
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.0
        session = URLSession(configuration: cfg)
        state.brand = .sony
        state.modelName = CameraBrand.sony.defaultModel
        state.codec = CameraBrand.sony.defaultCodec
    }

    func connect() {
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateStatus("Sony Connecting…", isConnected: false)
        }
        sendRPC(method: "startRecMode", params: []) { [weak self] result in
            guard let self = self else { return }
            if result != nil {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Sony Wi-Fi", isConnected: true)
                    self.delegate?.transportDidUpdateState(self.state)
                }
                self.sendRPC(method: "startLiveview", params: []) { _ in }
                self.sendRPC(method: "getEvent", params: [false]) { eventJson in
                    guard let res = eventJson?["result"] as? [Any] else { return }
                    for item in res {
                        if let dict = item as? [String: Any],
                           let type = dict["type"] as? String {
                            if type == "isoSpeedRate", let v = dict["currentIsoSpeedRate"] as? String { self.state.iso = v }
                            if type == "shutterSpeed", let v = dict["currentShutterSpeed"] as? String { self.state.shutterSpeed = v }
                            if type == "fNumber", let v = dict["currentFNumber"] as? String { self.state.aperture = "f/\(v)" }
                        }
                    }
                    DispatchQueue.main.async {
                        self.delegate?.transportDidUpdateState(self.state)
                    }
                }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Unreachable", isConnected: false)
                    self.delegate?.transportDidFailWithError("Could not reach Sony Camera Remote API at \(self.host):\(self.port). Join the camera's Wi-Fi and enable 'Ctrl w/ Smartphone'.")
                }
            }
        }
    }

    func stop() {}

    func toggleRecording() {
        let method = state.isRecording ? "stopMovieRec" : "startMovieRec"
        sendRPC(method: method, params: []) { [weak self] json in
            guard let self = self else { return }
            if json != nil {
                self.state.isRecording.toggle()
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidFailWithError("Sony record command failed. Ensure camera is in Movie mode.")
                }
            }
        }
    }

    func setParameter(path: String, value: String) {
        let method: String
        var cleanVal = value
        switch path {
        case "iso": method = "setIsoSpeedRate"
        case "tv": method = "setShutterSpeed"
        case "av":
            method = "setFNumber"
            cleanVal = value.replacingOccurrences(of: "f/", with: "")
        case "wb": method = "setWhiteBalance"
        default: return
        }
        sendRPC(method: method, params: [cleanVal]) { [weak self] json in
            guard let self = self, json != nil else { return }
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

    private func sendRPC(method: String, params: [Any], completion: @escaping ([String: Any]?) -> Void) {
        guard let url = endpointURL else {
            completion(nil)
            return
        }
        requestId += 1
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "method": method,
            "params": params,
            "id": requestId,
            "version": "1.0"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        session.dataTask(with: req) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["error"] == nil else {
                completion(nil)
                return
            }
            completion(json)
        }.resume()
    }
}
