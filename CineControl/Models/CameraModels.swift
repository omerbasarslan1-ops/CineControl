import UIKit

enum CameraBrand: Int, CaseIterable, Codable {
    case canon = 0
    case sony = 1
    case fujifilm = 2
    case panasonic = 3

    var name: String {
        switch self {
        case .canon: return "Canon"
        case .sony: return "Sony"
        case .fujifilm: return "Fujifilm"
        case .panasonic: return "Panasonic"
        }
    }

    var shortBadge: String {
        switch self {
        case .canon: return "EOS"
        case .sony: return "ALPHA"
        case .fujifilm: return "FUJI"
        case .panasonic: return "LUMIX"
        }
    }

    var accentColor: UIColor {
        switch self {
        case .canon: return UIColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1.0)
        case .sony: return UIColor(red: 0.980, green: 0.520, blue: 0.140, alpha: 1.0)
        case .fujifilm: return UIColor(red: 0.220, green: 0.878, blue: 0.486, alpha: 1.0)
        case .panasonic: return UIColor(red: 0.240, green: 0.680, blue: 0.980, alpha: 1.0)
        }
    }

    var defaultModel: String {
        switch self {
        case .canon: return "Canon EOS R8"
        case .sony: return "Sony A7 IV / FX3"
        case .fujifilm: return "Fujifilm X-H2S"
        case .panasonic: return "LUMIX S5II / GH6"
        }
    }

    var defaultHost: String {
        switch self {
        case .canon: return "192.168.1.2"
        case .sony: return "192.168.122.1"
        case .fujifilm: return "192.168.0.1"
        case .panasonic: return "192.168.54.1"
        }
    }

    var defaultPort: Int {
        switch self {
        case .canon: return 15740
        case .sony: return 8080
        case .fujifilm: return 55740
        case .panasonic: return 80
        }
    }

    var defaultCodec: String {
        switch self {
        case .canon: return "4K 10-bit C-Log3"
        case .sony: return "XAVC S 4:2:2 S-Log3"
        case .fujifilm: return "ProRes 422 F-Log2"
        case .panasonic: return "4K 10-bit V-Log"
        }
    }

    var setupInstructions: String {
        switch self {
        case .canon:
            return "Canon EOS R8: Choose 'Connect to smartphone (tablet)' -> Wi-Fi. Pair once; leave protocol on PTP/IP (192.168.1.2:15740) for direct live view & recording without CCAPI activation, or switch to CCAPI (port 8080) if enabled."
        case .sony:
            return "Sony Alpha / FX / ZV: Enable 'Ctrl w/ Smartphone' over Wi-Fi (192.168.122.1:8080). CineControl sends JSON-RPC live view & movie record commands."
        case .fujifilm:
            return "Fujifilm X / GFX: Join camera Wi-Fi AP (192.168.0.1:55740). For iOS 13–26 you can also use USB PTP."
        case .panasonic:
            return "Panasonic LUMIX GH / S: Join camera Wi-Fi (192.168.54.1:80). CineControl controls live view, exposure, and recording via cam.cgi."
        }
    }
}

enum CanonWiFiProtocol: Int, CaseIterable, Codable {
    case ptpIP = 0
    case ccapi = 1

    var title: String {
        switch self {
        case .ptpIP: return "PTP/IP (15740)"
        case .ccapi: return "CCAPI (8080)"
        }
    }

    var defaultPort: Int {
        return self == .ptpIP ? 15740 : 8080
    }
}

enum ConnectionMode: Int, CaseIterable, Codable {
    case wifi = 0
    case usb = 1
    case bluetooth = 2
    case testChart = 3

    var title: String {
        switch self {
        case .wifi: return "Wi-Fi"
        case .usb: return "USB"
        case .bluetooth: return "BLE"
        case .testChart: return "Test"
        }
    }
}

enum HUDLayoutMode: Int, CaseIterable, Codable {
    case standard = 0
    case fullScreen = 1

    var label: String {
        return self == .standard ? "HUD" : "FULL"
    }

    func next() -> HUDLayoutMode {
        return self == .standard ? .fullScreen : .standard
    }
}

enum AspectGuide: Int, CaseIterable, Codable {
    case off = 0
    case ratio16x9 = 1
    case ratio239 = 2
    case ratio4x3 = 3
    case ratio9x16 = 4
    case thirds = 5

    var label: String {
        switch self {
        case .off: return "OFF"
        case .ratio16x9: return "16:9"
        case .ratio239: return "2.39"
        case .ratio4x3: return "4:3"
        case .ratio9x16: return "9:16"
        case .thirds: return "3x3"
        }
    }

    func next() -> AspectGuide {
        return AspectGuide(rawValue: (self.rawValue + 1) % AspectGuide.allCases.count) ?? .off
    }
}

enum AnamorphicMode: Int, CaseIterable, Codable {
    case off = 0
    case x133 = 1
    case x15 = 2
    case x18 = 3
    case x20 = 4

    var label: String {
        switch self {
        case .off: return "1.0x"
        case .x133: return "1.33x"
        case .x15: return "1.5x"
        case .x18: return "1.8x"
        case .x20: return "2.0x"
        }
    }

    var scaleX: CGFloat {
        switch self {
        case .off: return 1.0
        case .x133: return 1.33
        case .x15: return 1.50
        case .x18: return 1.80
        case .x20: return 2.00
        }
    }

    func next() -> AnamorphicMode {
        return AnamorphicMode(rawValue: (self.rawValue + 1) % AnamorphicMode.allCases.count) ?? .off
    }
}

enum LookPreset: Int, CaseIterable, Codable {
    case off = 0
    case rec709 = 1
    case monochrome = 2
    case tealOrange = 3
    case warmFilm = 4

    var label: String {
        switch self {
        case .off: return "OFF"
        case .rec709: return "709"
        case .monochrome: return "B&W"
        case .tealOrange: return "TEAL"
        case .warmFilm: return "WARM"
        }
    }

    func next() -> LookPreset {
        return LookPreset(rawValue: (self.rawValue + 1) % LookPreset.allCases.count) ?? .off
    }
}

enum ScopeDisplayMode: Int, CaseIterable, Codable {
    case lumaWaveform = 0
    case rgbParade = 1

    var label: String {
        return self == .lumaWaveform ? "LUMA" : "PARADE"
    }

    func next() -> ScopeDisplayMode {
        return self == .lumaWaveform ? .rgbParade : .lumaWaveform
    }
}

enum PeakingColor: Int, CaseIterable, Codable {
    case green = 0
    case red = 1
    case cyan = 2

    var label: String {
        switch self {
        case .green: return "GRN"
        case .red: return "RED"
        case .cyan: return "CYN"
        }
    }

    var rgb: (UInt8, UInt8, UInt8) {
        switch self {
        case .green: return (56, 235, 128)
        case .red: return (255, 68, 68)
        case .cyan: return (56, 204, 255)
        }
    }
}

struct TakeLogEntry: Codable {
    let takeNumber: Int
    let timestamp: String
    let brand: String
    let model: String
    let durationSeconds: Int
    let fps: String
    let iso: String
    let shutter: String
    let aperture: String
    let whiteBalance: String
    let codec: String
    var isGoodTake: Bool = false
    var markers: [Int] = []

    var formattedDuration: String {
        let h = durationSeconds / 3600
        let m = (durationSeconds % 3600) / 60
        let s = durationSeconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    var formattedMarkers: String {
        if markers.isEmpty { return "" }
        return markers.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }.joined(separator: " ")
    }
}

enum TakeLogStore {
    private static let key = "com.cinecontrol.takelog.v5"

    static func load() -> [TakeLogEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([TakeLogEntry].self, from: data) else {
            return []
        }
        return list
    }

    static func save(_ takes: [TakeLogEntry]) {
        if let data = try? JSONEncoder().encode(takes) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct CameraExposureState {
    var brand: CameraBrand = .canon
    var modelName: String = "Canon EOS R8"
    var iso: String = "800"
    var shutterSpeed: String = "1/50"
    var aperture: String = "f/2.8"
    var whiteBalance: String = "5600K"
    var batteryText: String = "--%"
    var cardRemaining: String = "--"
    var frameRate: String = "24p"
    var codec: String = "4K 10-bit C-Log3"
    var isRecording: Bool = false

    var availableISO: [String] = ["100", "200", "400", "800", "1600", "3200", "6400", "12800"]
    var availableShutter: [String] = ["1/24", "1/25", "1/48", "1/50", "1/60", "1/100", "1/125", "1/250", "1/500", "1/1000"]
    var availableAperture: [String] = ["f/1.4", "f/1.8", "f/2.0", "f/2.8", "f/4.0", "f/5.6", "f/8.0", "f/11", "f/16"]
    var availableWB: [String] = ["auto", "3200K", "4300K", "5600K", "6500K", "daylight", "tungsten", "cloudy"]
    var availableFPS: [String] = ["23.98", "24p", "25p", "29.97", "30p", "50p", "60p", "120p"]

    /// Computes approximate cinema shutter angle (e.g., 24p + 1/50 = 173°).
    var shutterAngleText: String? {
        let fpsClean = frameRate.replacingOccurrences(of: "p", with: "")
        guard let fpsVal = Double(fpsClean), fpsVal > 0 else { return nil }
        guard shutterSpeed.hasPrefix("1/"),
              let denom = Double(shutterSpeed.dropFirst(2)),
              denom > 0 else { return nil }
        let angle = (fpsVal / denom) * 360.0
        guard angle > 0 && angle <= 360.0 else { return nil }
        return "\(Int(round(angle)))°"
    }
}

struct MonitorSettings: Codable {
    // REAL CAMERA FIRST — no demo by default!
    var brand: CameraBrand = .canon
    var canonProtocol: CanonWiFiProtocol = .ptpIP
    var mode: ConnectionMode = .wifi
    var host: String = "192.168.1.2"
    var port: Int = 15740
    var autoReconnect: Bool = true
    var layoutMode: HUDLayoutMode = .standard
    var showZebra: Bool = true
    var zebraThreshold: Float = 95.0
    var showFalseColor: Bool = false
    var showPeaking: Bool = false
    var peakingColor: PeakingColor = .green
    var showWaveform: Bool = true
    var showHistogram: Bool = true
    var scopeMode: ScopeDisplayMode = .lumaWaveform
    var aspectGuide: AspectGuide = .ratio16x9
    var showSafeAreas: Bool = false
    var showLevel: Bool = false
    var lookPreset: LookPreset = .off
    var anamorphic: AnamorphicMode = .off
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false
    var confirmBeforeStop: Bool = true

    private static let storageKey = "com.cinecontrol.settings.v5"
    private static let legacyKey = "com.cinecontrol.settings.v3"

    static func load() -> MonitorSettings {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(MonitorSettings.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: legacyKey),
           let decoded = try? JSONDecoder().decode(MonitorSettings.self, from: data) {
            return decoded
        }
        return MonitorSettings()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: MonitorSettings.storageKey)
        }
    }
}

enum MonitorPalette {
    static let background = UIColor(red: 0.043, green: 0.047, blue: 0.055, alpha: 1.0)
    static let surface = UIColor(red: 0.082, green: 0.090, blue: 0.106, alpha: 1.0)
    static let surfaceElevated = UIColor(red: 0.125, green: 0.137, blue: 0.161, alpha: 1.0)
    static let border = UIColor(red: 0.210, green: 0.228, blue: 0.262, alpha: 1.0)
    static let textPrimary = UIColor(red: 0.945, green: 0.953, blue: 0.965, alpha: 1.0)
    static let textMuted = UIColor(red: 0.565, green: 0.600, blue: 0.659, alpha: 1.0)
    static let accentAmber = UIColor(red: 0.980, green: 0.720, blue: 0.200, alpha: 1.0)
    static let accentGreen = UIColor(red: 0.220, green: 0.878, blue: 0.486, alpha: 1.0)
    static let accentRed = UIColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1.0)
    static let accentCyan = UIColor(red: 0.240, green: 0.780, blue: 0.960, alpha: 1.0)
    static let accentMagenta = UIColor(red: 0.920, green: 0.340, blue: 0.780, alpha: 1.0)

    static func monoFont(size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont {
        if #available(iOS 13.0, *) {
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        } else {
            return UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        }
    }
}
