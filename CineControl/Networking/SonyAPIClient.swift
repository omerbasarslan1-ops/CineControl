import UIKit

/// Sony Alpha / FX / ZV Camera Remote API (JSON-RPC over HTTP, default 192.168.122.1:8080).
/// v4.0: Adds real Sony binary Live View JPEG stream parser (8-byte common + 128-byte payload header).
final class SonyAPIClient: NSObject, CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.122.1"
    var port: Int = 8080
    var autoReconnect: Bool = true

    private var session: URLSession!
    private var streamTask: URLSessionDataTask?
    private var streamBuffer = Data()
    private var state = CameraExposureState()
    private var requestId = 1

    private var endpointURL: URL? { return URL(string: "http://\(host):\(port)/sony/camera") }

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6.0
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        state.brand = .sony
        state.modelName = CameraBrand.sony.defaultModel
        state.codec = CameraBrand.sony.defaultCodec
    }

    func connect() {
        stop()
        DispatchQueue.main.async { self.delegate?.transportDidUpdateStatus("Sony Connecting…", isConnected: false) }
        sendRPC(method: "startRecMode", params: []) { [weak self] result in
            guard let self = self else { return }
            if result != nil {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Sony LIVE", isConnected: true)
                    self.delegate?.transportDidUpdateState(self.state)
                }
                self.sendRPC(method: "startLiveview", params: []) { [weak self] lvJson in
                    guard let self = self,
                          let res = lvJson?["result"] as? [Any],
                          let urlStr = res.first as? String,
                          let lvURL = URL(string: urlStr) else { return }
                    self.streamBuffer.removeAll()
                    let task = self.session.dataTask(with: lvURL)
                    self.streamTask = task
                    task.resume()
                }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Waiting Sony…", isConnected: false)
                }
            }
        }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        streamBuffer.removeAll()
    }

    func toggleRecording() {
        let method = state.isRecording ? "stopMovieRec" : "startMovieRec"
        sendRPC(method: method, params: []) { [weak self] json in
            guard let self = self else { return }
            if json != nil {
                self.state.isRecording.toggle()
                DispatchQueue.main.async { self.delegate?.transportDidUpdateState(self.state) }
            } else {
                DispatchQueue.main.async { self.delegate?.transportDidFailWithError("Sony record failed. Switch to Movie mode.") }
            }
        }
    }

    func triggerAF() {
        sendRPC(method: "actHalfPressShutter", params: []) { [weak self] _ in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.45) {
                self?.sendRPC(method: "cancelHalfPressShutter", params: []) { _ in }
            }
        }
    }

    func setParameter(path: String, value: String) {
        let method: String
        var cleanVal = value
        switch path {
        case "iso": method = "setIsoSpeedRate"
        case "tv": method = "setShutterSpeed"
        case "av": method = "setFNumber"; cleanVal = value.replacingOccurrences(of: "f/", with: "")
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
        guard let url = endpointURL else { completion(nil); return }
        requestId += 1
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["method": method, "params": params, "id": requestId, "version": "1.0"]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        session.dataTask(with: req) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["error"] == nil else {
                completion(nil); return
            }
            completion(json)
        }.resume()
    }
}

extension SonyAPIClient: URLSessionDataDelegate {
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask == streamTask else { return }
        streamBuffer.append(data)

        while streamBuffer.count >= 136 {
            let bytes = [UInt8](streamBuffer.prefix(136))
            guard bytes[0] == 0xFF else {
                if let nextStart = streamBuffer.firstIndex(of: 0xFF) {
                    streamBuffer.removeSubrange(0..<nextStart)
                } else {
                    streamBuffer.removeAll()
                }
                continue
            }
            let payloadType = bytes[1]
            let jpegSize = (Int(bytes[12]) << 16) | (Int(bytes[13]) << 8) | Int(bytes[14])
            let paddingSize = Int(bytes[15])
            let totalNeeded = 8 + 128 + jpegSize + paddingSize
            guard jpegSize > 0, jpegSize < 5_000_000 else {
                streamBuffer.removeFirst(1)
                continue
            }
            guard streamBuffer.count >= totalNeeded else { break }
            if payloadType == 0x01 {
                let jpegData = streamBuffer.subdata(in: 136..<(136 + jpegSize))
                if let img = UIImage(data: jpegData) {
                    DispatchQueue.main.async { self.delegate?.transportDidReceiveFrame(img) }
                }
            }
            streamBuffer.removeSubrange(0..<totalNeeded)
        }
    }
}
