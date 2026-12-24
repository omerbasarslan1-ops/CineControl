import UIKit

/// Canon EOS R8 / R5 / R6 / R10 / R50 CCAPI client over Wi-Fi (iOS 12.0–26).
final class CCAPIClient: CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.1.2"
    var port: Int = 8080

    private let session: URLSession
    private let queue = DispatchQueue(label: "com.cinecontrol.canon", qos: .userInitiated)
    private var isStreaming = false
    private var state = CameraExposureState()
    private var pollTimer: DispatchSourceTimer?

    private var baseURL: String { return "http://\(host):\(port)" }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.0
        cfg.timeoutIntervalForResource = 6.0
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
        state.brand = .canon
        state.modelName = CameraBrand.canon.defaultModel
        state.codec = CameraBrand.canon.defaultCodec
    }

    func connect() {
        stop()
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateStatus("Canon Connecting…", isConnected: false)
        }
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/deviceinformation") else { return }
        session.dataTask(with: url) { [weak self] data, response, error in
            guard let self = self else { return }
            if error == nil,
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let name = json["productname"] as? String {
                    self.state.modelName = name
                }
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Canon Wi-Fi", isConnected: true)
                    self.delegate?.transportDidUpdateState(self.state)
                }
                self.startLiveView()
                self.startPolling()
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Unreachable", isConnected: false)
                    self.delegate?.transportDidFailWithError("Could not reach Canon CCAPI at \(self.baseURL). Enable CCAPI on your EOS camera and verify Wi-Fi.")
                }
            }
        }.resume()
    }

    func stop() {
        isStreaming = false
        pollTimer?.cancel()
        pollTimer = nil
    }

    private func startPolling() {
        pollTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 2.0)
        timer.setEventHandler { [weak self] in self?.fetchSettings() }
        timer.resume()
        pollTimer = timer
    }

    private func fetchSettings() {
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/settings") else { return }
        session.dataTask(with: url) { [weak self] data, response, error in
            guard let self = self,
                  error == nil,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

            if let d = json["iso"] as? [String: Any], let v = d["value"] as? String { self.state.iso = v }
            if let d = json["tv"] as? [String: Any], let v = d["value"] as? String { self.state.shutterSpeed = v }
            if let d = json["av"] as? [String: Any], let v = d["value"] as? String { self.state.aperture = v }
            if let d = json["wb"] as? [String: Any], let v = d["value"] as? String { self.state.whiteBalance = v }
            if let d = json["av"] as? [String: Any], let abl = d["ability"] as? [String], !abl.isEmpty {
                self.state.availableAperture = abl
            }
            DispatchQueue.main.async {
                self.delegate?.transportDidUpdateState(self.state)
            }
        }.resume()
    }

    private func startLiveView() {
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/liveview") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["liveviewsize": "medium", "cameradisplay": "on"])
        session.dataTask(with: req) { [weak self] _, _, _ in
            guard let self = self else { return }
            self.isStreaming = true
            self.pullFrame()
        }.resume()
    }

    private func pullFrame() {
        guard isStreaming, let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/liveview/flip") else { return }
        session.dataTask(with: url) { [weak self] data, response, error in
            guard let self = self, self.isStreaming else { return }
            if let data = data,
               error == nil,
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let img = UIImage(data: data) {
                DispatchQueue.main.async { self.delegate?.transportDidReceiveFrame(img) }
                self.queue.asyncAfter(deadline: .now() + 0.03) { self.pullFrame() }
            } else {
                self.queue.asyncAfter(deadline: .now() + 0.25) { self.pullFrame() }
            }
        }.resume()
    }

    func toggleRecording() {
        let start = !state.isRecording
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/control/recbutton") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["action": start ? "start" : "stop"])
        session.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            if error == nil, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                self.state.isRecording = start
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidFailWithError("Canon record command failed. Switch EOS body to Movie mode.")
                }
            }
        }.resume()
    }

    func setParameter(path: String, value: String) {
        let apiPath: String
        switch path {
        case "iso": apiPath = "iso"
        case "tv": apiPath = "tv"
        case "av": apiPath = "av"
        case "wb": apiPath = "wb"
        default: return
        }
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/settings/\(apiPath)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["value": value])
        session.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            if error == nil, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                switch path {
                case "iso": self.state.iso = value
                case "tv": self.state.shutterSpeed = value
                case "av": self.state.aperture = value
                case "wb": self.state.whiteBalance = value
                default: break
                }
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            }
        }.resume()
    }
}
