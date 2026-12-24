import UIKit
import Foundation

/// Real Canon EOS PTP/IP Wi-Fi Client (TCP port 15740).
/// Identifies itself to the Canon EOS R8 like Canon's official Camera Connect iPhone app,
/// without requiring CCAPI activation. Works natively on iOS 12.5.8 through iOS 26.
final class CanonPTPIPClient: CameraTransportProtocol {

    weak var delegate: CameraTransportDelegate?
    var host: String = "192.168.1.2"
    var port: Int = 15740
    var autoReconnect: Bool = true

    private let ioQueue = DispatchQueue(label: "com.cinecontrol.canon.ptpip", qos: .userInitiated)
    private var cmdSocket: Int32 = -1
    private var evtSocket: Int32 = -1
    private var transactionID: UInt32 = 1
    private var connectionNumber: UInt32 = 0
    private var isRunning = false
    private var isStreamingLiveView = false
    private var state = CameraExposureState()
    private var lastKeepAlive = Date()

    // Fixed friendly GUID so Canon EOS R8 recognizes this device consistently across reconnects
    private let clientGUID: [UInt8] = [
        0x43, 0x49, 0x4E, 0x45, 0x43, 0x54, 0x52, 0x4C,
        0x52, 0x38, 0x41, 0x50, 0x50, 0x30, 0x30, 0x31
    ]
    private let friendlyName = "CineControl iPhone"

    init() {
        state.brand = .canon
        state.modelName = "Canon EOS R8"
        state.codec = CameraBrand.canon.defaultCodec
    }

    func connect() {
        stop()
        isRunning = true
        DispatchQueue.main.async {
            self.delegate?.transportDidUpdateStatus("PTP/IP Linking…", isConnected: false)
        }
        ioQueue.async { [weak self] in
            self?.runSessionLoop()
        }
    }

    func stop() {
        isRunning = false
        isStreamingLiveView = false
        closeSockets()
    }

    private func closeSockets() {
        if cmdSocket >= 0 { close(cmdSocket); cmdSocket = -1 }
        if evtSocket >= 0 { close(evtSocket); evtSocket = -1 }
    }

    // MARK: - Main Session & Auto-Reconnect Loop (30+ min reliability)

    private func runSessionLoop() {
        while isRunning {
            let cmd = openTCP(host: host, port: port, timeoutSec: 5)
            guard cmd >= 0 else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Waiting for R8…", isConnected: false)
                }
                if !autoReconnect { break }
                Thread.sleep(forTimeInterval: 2.5)
                continue
            }
            cmdSocket = cmd

            // 1. Send Init Command Request (Packet Type 0x01)
            guard sendInitCommandRequest(), let connID = readInitCommandAck() else {
                closeSockets()
                if !autoReconnect {
                    DispatchQueue.main.async {
                        self.delegate?.transportDidFailWithError("Canon PTP/IP rejected handshake. Confirm EOS R8 is in Wi-Fi Smartphone mode.")
                    }
                    break
                }
                Thread.sleep(forTimeInterval: 2.0)
                continue
            }
            connectionNumber = connID

            // 2. Open Event Channel & send Init Event Request (Packet Type 0x03)
            let evt = openTCP(host: host, port: port, timeoutSec: 5)
            guard evt >= 0, sendInitEventRequest(connNumber: connID, on: evt) else {
                closeSockets()
                if !autoReconnect { break }
                Thread.sleep(forTimeInterval: 2.0)
                continue
            }
            evtSocket = evt
            transactionID = 1

            // 3. Standard PTP OpenSession (0x1002)
            _ = performOperation(code: 0x1002, params: [1])
            // 4. Canon EOS SetRemoteMode (0x9114) = 1
            _ = performOperation(code: 0x9114, params: [1])
            // 5. Canon EOS SetEventMode (0x9115) = 1
            _ = performOperation(code: 0x9115, params: [1])
            // 6. Enable Live View Output (0x9110 SetPropValue: 0xD1B0 = 0x02 PC/App output)
            _ = setEOSProperty(code: 0xD1B0, value: 0x02)

            isStreamingLiveView = true
            lastKeepAlive = Date()

            DispatchQueue.main.async {
                self.delegate?.transportDidUpdateStatus("Canon R8 LIVE", isConnected: true)
                self.delegate?.transportDidUpdateState(self.state)
            }

            // 7. Continuous Live View + Keep-Alive Loop
            while isRunning && isStreamingLiveView && cmdSocket >= 0 {
                if let frame = fetchLiveViewJPEG() {
                    DispatchQueue.main.async {
                        self.delegate?.transportDidReceiveFrame(frame)
                    }
                    usleep(45_000) // ~20 fps cap to stay cool & stable on iPad mini 2
                } else {
                    // Heartbeat GetEventData (0x9116) keeps session alive for 30+ min shoots
                    if Date().timeIntervalSince(lastKeepAlive) > 2.5 {
                        if performOperation(code: 0x9116, params: []) == nil {
                            // Socket dropped -> break out and auto-reconnect
                            break
                        }
                        lastKeepAlive = Date()
                    }
                    usleep(80_000)
                }
            }

            closeSockets()
            if isRunning && autoReconnect {
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateStatus("Reconnecting…", isConnected: false)
                }
                Thread.sleep(forTimeInterval: 1.5)
            } else {
                break
            }
        }
    }

    // MARK: - Controls

    func toggleRecording() {
        let start = !state.isRecording
        ioQueue.async { [weak self] in
            guard let self = self, self.cmdSocket >= 0 else {
                DispatchQueue.main.async {
                    self?.delegate?.transportDidFailWithError("Connect to Canon EOS R8 over Wi-Fi first.")
                }
                return
            }
            // Canon EOS Movie Record property 0xD1B8: 4 = start movie record, 0 = stop
            let recValue: UInt32 = start ? 4 : 0
            let ok = self.setEOSProperty(code: 0xD1B8, value: recValue)
            if ok {
                self.state.isRecording = start
                DispatchQueue.main.async {
                    self.delegate?.transportDidUpdateState(self.state)
                }
            } else {
                DispatchQueue.main.async {
                    self.delegate?.transportDidFailWithError("EOS R8 ignored record command. Ensure the camera dial is in Movie mode.")
                }
            }
        }
    }

    func setParameter(path: String, value: String) {
        ioQueue.async { [weak self] in
            guard let self = self, self.cmdSocket >= 0 else { return }
            switch path {
            case "iso":
                self.state.iso = value
                if let code = self.canonISOCode(value) { _ = self.setEOSProperty(code: 0xD103, value: code) }
            case "tv":
                self.state.shutterSpeed = value
                if let code = self.canonShutterCode(value) { _ = self.setEOSProperty(code: 0xD102, value: code) }
            case "av":
                self.state.aperture = value
                if let code = self.canonApertureCode(value) { _ = self.setEOSProperty(code: 0xD101, value: code) }
            case "wb":
                self.state.whiteBalance = value
                if let code = self.canonWBCode(value) { _ = self.setEOSProperty(code: 0xD10A, value: code) }
            case "fps":
                self.state.frameRate = value
            default:
                break
            }
            DispatchQueue.main.async {
                self.delegate?.transportDidUpdateState(self.state)
            }
        }
    }

    // MARK: - Live View Extractor (0x9153 GetViewfinderData)

    private func fetchLiveViewJPEG() -> UIImage? {
        guard let payload = performOperation(code: 0x9153, params: [0x00200000, 0x00, 0x00]) else {
            return nil
        }
        // Locate JPEG SOI (0xFF 0xD8) and EOI (0xFF 0xD9) markers inside Canon viewfinder packet
        let bytes = [UInt8](payload)
        var startIdx: Int?
        var endIdx: Int?
        let count = bytes.count
        guard count > 4 else { return nil }

        for i in 0..<(count - 1) {
            if startIdx == nil && bytes[i] == 0xFF && bytes[i + 1] == 0xD8 {
                startIdx = i
                break
            }
        }
        guard let s = startIdx else { return nil }

        for i in stride(from: count - 2, through: s + 2, by: -1) {
            if bytes[i] == 0xFF && bytes[i + 1] == 0xD9 {
                endIdx = i + 2
                break
            }
        }
        guard let e = endIdx, e > s else { return nil }
        return UIImage(data: Data(bytes[s..<e]))
    }

    // MARK: - Canon PTP/IP Packet Builders

    private func sendInitCommandRequest() -> Bool {
        var packet = Data()
        packet.append(contentsOf: [0x01, 0x00, 0x00, 0x00]) // Init Command Request
        packet.append(contentsOf: clientGUID)
        // Friendly name as UTF-16LE null-terminated
        for scalar in friendlyName.utf16 {
            packet.append(UInt8(scalar & 0xFF))
            packet.append(UInt8((scalar >> 8) & 0xFF))
        }
        packet.append(contentsOf: [0x00, 0x00])
        // Protocol version 1.0 (0x00010000)
        packet.appendUInt32LE(0x00010000)

        var full = Data()
        full.appendUInt32LE(UInt32(packet.count + 4))
        full.append(packet)
        return writeAll(cmdSocket, data: full)
    }

    private func readInitCommandAck() -> UInt32? {
        guard let ack = readPacket(from: cmdSocket), ack.count >= 8 else { return nil }
        let pType = ack.readUInt32LE(at: 0)
        guard pType == 0x02 else { return nil } // Init Command Ack
        return ack.readUInt32LE(at: 4)
    }

    private func sendInitEventRequest(connNumber: UInt32, on fd: Int32) -> Bool {
        var full = Data()
        full.appendUInt32LE(12)
        full.appendUInt32LE(0x03) // Init Event Request
        full.appendUInt32LE(connNumber)
        guard writeAll(fd, data: full), let ack = readPacket(from: fd), ack.count >= 4 else { return false }
        return ack.readUInt32LE(at: 0) == 0x04 // Init Event Ack
    }

    private func setEOSProperty(code: UInt32, value: UInt32) -> Bool {
        let tx = nextTx()
        var req = Data()
        req.appendUInt32LE(18)
        req.appendUInt32LE(0x06) // Operation Request
        req.appendUInt32LE(0x02) // Data phase: Host -> Camera
        req.appendUInt16LE(0x9110) // EOS_SetDevicePropValueEx
        req.appendUInt32LE(tx)

        var payload = Data()
        payload.appendUInt32LE(12)
        payload.appendUInt32LE(code)
        payload.appendUInt32LE(value)

        var startData = Data()
        startData.appendUInt32LE(20)
        startData.appendUInt32LE(0x09) // Start Data
        startData.appendUInt32LE(tx)
        startData.appendUInt64LE(UInt64(payload.count))

        var endData = Data()
        endData.appendUInt32LE(UInt32(12 + payload.count))
        endData.appendUInt32LE(0x0C) // End Data
        endData.appendUInt32LE(tx)
        endData.append(payload)

        guard writeAll(cmdSocket, data: req),
              writeAll(cmdSocket, data: startData),
              writeAll(cmdSocket, data: endData),
              let resp = readPacket(from: cmdSocket),
              resp.count >= 6 else { return false }
        return resp.readUInt16LE(at: 4) == 0x2001 // OK
    }

    private func performOperation(code: UInt16, params: [UInt32]) -> Data? {
        guard cmdSocket >= 0 else { return nil }
        let tx = nextTx()
        let len = UInt32(18 + params.count * 4)
        var req = Data()
        req.appendUInt32LE(len)
        req.appendUInt32LE(0x06) // Operation Request
        req.appendUInt32LE(0x01) // No outgoing data
        req.appendUInt16LE(code)
        req.appendUInt32LE(tx)
        for p in params { req.appendUInt32LE(p) }
        guard writeAll(cmdSocket, data: req) else { return nil }

        var dataBuf = Data()
        while let pkt = readPacket(from: cmdSocket), pkt.count >= 4 {
            let pType = pkt.readUInt32LE(at: 0)
            if pType == 0x09 {
                continue // Start data
            } else if pType == 0x0A || pType == 0x0C {
                if pkt.count > 8 { dataBuf.append(pkt.subdata(in: 8..<pkt.count)) }
            } else if pType == 0x07 {
                // Operation response
                if pkt.count >= 6 && pkt.readUInt16LE(at: 4) == 0x2001 {
                    return dataBuf
                }
                return nil
            } else {
                break
            }
        }
        return nil
    }

    private func nextTx() -> UInt32 {
        let current = transactionID
        transactionID &+= 1
        if transactionID == 0 { transactionID = 1 }
        return current
    }

    // MARK: - POSIX Socket Helpers

    private func openTCP(host: String, port: Int, timeoutSec: Int) -> Int32 {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return -1 }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }

        var tv = timeval(tv_sec: timeoutSec, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if res == 0 { return fd }
        close(fd)
        return -1
    }

    private func writeAll(_ fd: Int32, data: Data) -> Bool {
        return data.withUnsafeBytes { rawPtr in
            guard let base = rawPtr.baseAddress else { return false }
            var sent = 0
            while sent < data.count {
                let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    private func readExact(_ fd: Int32, count: Int) -> Data? {
        var buf = [UInt8](repeating: 0, count: count)
        var got = 0
        while got < count {
            let n = buf.withUnsafeMutableBytes { rawPtr in
                Darwin.recv(fd, rawPtr.baseAddress!.advanced(by: got), count - got, 0)
            }
            if n <= 0 { return nil }
            got += n
        }
        return Data(buf)
    }

    private func readPacket(from fd: Int32) -> Data? {
        guard let lenData = readExact(fd, count: 4) else { return nil }
        let totalLen = Int(lenData.readUInt32LE(at: 0))
        guard totalLen >= 4 && totalLen < 12_000_000 else { return nil }
        if totalLen == 4 { return Data() }
        return readExact(fd, count: totalLen - 4)
    }

    // MARK: - Canon Property Lookup Tables

    private func canonISOCode(_ str: String) -> UInt32? {
        let map: [String: UInt32] = [
            "100": 0x48, "200": 0x50, "400": 0x58, "800": 0x60,
            "1600": 0x68, "3200": 0x70, "6400": 0x78, "12800": 0x80
        ]
        return map[str]
    }

    private func canonShutterCode(_ str: String) -> UInt32? {
        let map: [String: UInt32] = [
            "1/24": 0x58, "1/25": 0x5B, "1/48": 0x64, "1/50": 0x65,
            "1/60": 0x68, "1/100": 0x6D, "1/125": 0x70, "1/250": 0x78,
            "1/500": 0x80, "1/1000": 0x88
        ]
        return map[str]
    }

    private func canonApertureCode(_ str: String) -> UInt32? {
        let map: [String: UInt32] = [
            "f/1.4": 0x10, "f/1.8": 0x15, "f/2.0": 0x18, "f/2.8": 0x20,
            "f/4.0": 0x28, "f/5.6": 0x30, "f/8.0": 0x38, "f/11": 0x40, "f/16": 0x48
        ]
        return map[str]
    }

    private func canonWBCode(_ str: String) -> UInt32? {
        let map: [String: UInt32] = [
            "auto": 0, "daylight": 1, "cloudy": 2, "tungsten": 3,
            "3200K": 9, "4300K": 9, "5600K": 9, "6500K": 9
        ]
        return map[str]
    }
}

private extension Data {
    mutating func appendUInt16LE(_ v: UInt16) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    mutating func appendUInt32LE(_ v: UInt32) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    mutating func appendUInt64LE(_ v: UInt64) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    func readUInt16LE(at offset: Int) -> UInt16 {
        return UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }
    func readUInt32LE(at offset: Int) -> UInt32 {
        return UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
