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
        case .canon: return 8080
        case .sony: return 8080
        case .fujifilm: return 55740
        case .panasonic: return 80
        }
    }

    var wifiProtocolLabel: String {
        switch self {
        case .canon: return "CCAPI HTTP REST"
        case .sony: return "Camera Remote JSON-RPC"
        case .fujifilm: return "PTP/IP TCP (55740)"
        case .panasonic: return "LUMIX cam.cgi HTTP"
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
            return "Canon EOS R8 / R5 / R6 / R50: Enable CCAPI on camera (via Canon CCAPI tool) and join the camera Wi-Fi or local network. Default IP 192.168.1.2:8080. Switch body to Movie mode for recording."
        case .sony:
            return "Sony Alpha / FX / ZV: Enable 'Ctrl w/ Smartphone' (Camera Remote API) on Wi-Fi. Default endpoint 192.168.122.1:8080. On newer bodies with USB/BLE, use USB (iOS 13+) or Bluetooth trigger."
        case .fujifilm:
            return "Fujifilm X / GFX: Connect to the camera's Wi-Fi AP (default 192.168.0.1, PTP/IP port 55740). For full live view & exposure control on iOS 13–26, USB PTP or BLE remote trigger is also supported."
        case .panasonic:
            return "Panasonic LUMIX GH / S: Connect to the LUMIX Wi-Fi network (default 192.168.54.1, port 80). CineControl sends cam.cgi commands for live view start, exposure, and record start/stop."
        }
    }
}

enum ConnectionMode: Int, CaseIterable, Codable {
    case demo = 0
    case wifi = 1
    case usb = 2
    case bluetooth = 3

    var title: String {
        switch self {
        case .demo: return "Demo"
        case .wifi: return "Wi-Fi"
        case .usb: return "USB"
        case .bluetooth: return "BLE"
        }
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

enum ScopeDisplayMode: Int, CaseIterable, Codable {
    case lumaWaveform = 0
    case rgbParade = 1

    var label: String {
        switch self {
        case .lumaWaveform: return "LUMA"
        case .rgbParade: return "PARADE"
        }
    }

    func next() -> ScopeDisplayMode {
        return ScopeDisplayMode(rawValue: (self.rawValue + 1) % ScopeDisplayMode.allCases.count) ?? .lumaWaveform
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

    var formattedDuration: String {
        let h = durationSeconds / 3600
        let m = (durationSeconds % 3600) / 60
        let s = durationSeconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
}

struct CameraExposureState {
    var brand: CameraBrand = .canon
    var modelName: String = "Canon EOS R8"
    var iso: String = "800"
    var shutterSpeed: String = "1/50"
    var aperture: String = "f/2.8"
    var whiteBalance: String = "5600K"
    var evComp: String = "0.0"
    var batteryText: String = "84%"
    var cardRemaining: String = "118m"
    var frameRate: String = "24p"
    var resolution: String = "4K"
    var codec: String = "4K 10-bit C-Log3"
    var focusMode: String = "AF-C"
    var audioLevelL: Float = 0.42
    var audioLevelR: Float = 0.38
    var isRecording: Bool = false

    var availableISO: [String] = ["100", "200", "400", "800", "1600", "3200", "6400", "12800"]
    var availableShutter: [String] = ["1/24", "1/25", "1/48", "1/50", "1/60", "1/100", "1/125", "1/250", "1/500", "1/1000"]
    var availableAperture: [String] = ["f/1.4", "f/1.8", "f/2.0", "f/2.8", "f/4.0", "f/5.6", "f/8.0", "f/11", "f/16"]
    var availableWB: [String] = ["auto", "3200K", "4300K", "5600K", "6500K", "daylight", "tungsten", "cloudy"]
    var availableFPS: [String] = ["23.98", "24p", "25p", "29.97", "30p", "50p", "60p", "120p"]
}

struct MonitorSettings: Codable {
    var brand: CameraBrand = .canon
    var mode: ConnectionMode = .demo
    var host: String = "192.168.1.2"
    var port: Int = 8080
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
    var anamorphic: AnamorphicMode = .off
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false
    var confirmBeforeStop: Bool = true

    private static let storageKey = "com.cinecontrol.settings.v2"

    static func load() -> MonitorSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(MonitorSettings.self, from: data) else {
            return MonitorSettings()
        }
        return decoded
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
