import UIKit

/// Canon EOS R8 / R5 / R6 / R10 / R50 CCAPI client over Wi-Fi (HTTP port 8080, iOS 12–26).
/// v4.0: Adds storage/card polling, real AF half-press trigger, and auto-reconnect heartbeat.
final class CCAPIClient: CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.1.2"
    var port: Int = 8080
    var autoReconnect: Bool = true

    private let session: URLSession
    private let queue = DispatchQueue(label: "com.cinecontrol.canon.ccapi", qos: .userInitiated)
    private var isRunning = false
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
        isRunning = true
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateStatus("CCAPI Connecting…", isConnected: false)
        }
        attemptConnect()
    }

    private func attemptConnect() {
        guard isRunning, let url = URL(string: "\(baseURL)/ccapi/ver100/deviceinformation") else { return }
        session.dataTask(with: url) { [weak self] data, response, error in
            guard let self = self, self.isRunning else { return }
            if error == nil,
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let name = json["productname"] as? String { self.state.modelName = name }
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Canon CCAPI LIVE", isConnected: true)
                    self.delegate?.transportDidUpdateState(self.state)
                }
                self.startLiveView()
                self.startPolling()
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Waiting CCAPI…", isConnected: false)
                }
                if self.autoReconnect {
                    self.queue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                        self?.attemptConnect()
                    }
                }
            }
        }.resume()
    }

    func stop() {
        isRunning = false
        isStreaming = false
        pollTimer?.cancel()
        pollTimer = nil
    }

    private func startPolling() {
        pollTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 2.5)
        timer.setEventHandler { [weak self] in
            self?.fetchSettings()
            self?.fetchBatteryAndStorage()
        }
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
            DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
        }.resume()
    }

    private func fetchBatteryAndStorage() {
        if let url = URL(string: "\(baseURL)/ccapi/ver100/devicestatus/battery") {
            session.dataTask(with: url) { [weak self] data, _, _ in
                guard let self = self,
                      let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let level = json["level"] as? String else { return }
                self.state.batteryText = level.uppercased()
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            }.resume()
        }
        if let url = URL(string: "\(baseURL)/ccapi/ver100/devicestatus/storage") {
            session.dataTask(with: url) { [weak self] data, _, _ in
                guard let self = self,
                      let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = json["storagelist"] as? [[String: Any]],
                      let first = list.first,
                      let remain = first["contentsnumber"] as? Int else { return }
                self.state.cardRemaining = "\(remain)f"
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            }.resume()
        }
    }

    private func startLiveView() {
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/liveview") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["liveviewsize": "medium", "cameradisplay": "on"])
        session.dataTask(with: req) { [weak self] _, _, _ in
            guard let self = self, self.isRunning else { return }
            self.isStreaming = true
            self.pullFrame()
        }.resume()
    }

    private func pullFrame() {
        guard isRunning, isStreaming, let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/liveview/flip") else { return }
        session.dataTask(with: url) { [weak self] data, response, error in
            guard let self = self, self.isRunning, self.isStreaming else { return }
            if let data = data,
               error == nil,
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let img = UIImage(data: data) {
                DispatchQueue.main.async { self.delegate?.transportDidReceiveFrame(img) }
                self.queue.asyncAfter(deadline: .now() + 0.03) { self.pullFrame() }
            } else {
                self.queue.asyncAfter(deadline: .now() + 0.30) { self.pullFrame() }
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
                    self.delegate?.transportDidFailWithError("Canon CCAPI record failed. Switch EOS body to Movie mode.")
                }
            }
        }.resume()
    }

    func takePhoto() {
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/control/shutterbutton") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["af": true])
        session.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            if error != nil || !((200...299).contains((response as? HTTPURLResponse)?.statusCode ?? 0)) {
                DispatchQueue.main.async {
                    self.delegate?.transportDidFailWithError("CCAPI photo shutter failed")
                }
            }
        }.resume()
    }

    func focus(step: Int) {
        let size = min(max(abs(step), 1), 3)
        let dir = (step < 0 ? "near" : "far") + "\(size)"
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/control/drivefocus") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["value": dir])
        session.dataTask(with: req) { _, _, _ in }.resume()
    }

    func triggerAF() {
        guard let url = URL(string: "\(baseURL)/ccapi/ver100/shooting/control/shutterbutton") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["action": "half_press", "af": true])
        session.dataTask(with: req) { [weak self] _, _, _ in
            self?.queue.asyncAfter(deadline: .now() + 0.45) {
                var rel = URLRequest(url: url)
                rel.httpMethod = "POST"
                rel.setValue("application/json", forHTTPHeaderField: "Content-Type")
                rel.httpBody = try? JSONSerialization.data(withJSONObject: ["action": "release", "af": false])
                self?.session.dataTask(with: rel) { _, _, _ in }.resume()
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
