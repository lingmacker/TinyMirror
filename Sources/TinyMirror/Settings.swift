import Foundation

enum MirrorResolution: Int, CaseIterable {
    case hd = 720, fullHD = 1080, quadHD = 1440, ultraHD = 2160

    var width: Int { rawValue * 16 / 9 }
    var usesHEVC: Bool { rawValue > 1080 }
    var title: String {
        switch self {
        case .hd: return String(localized: "720p — Smooth", bundle: .appLocalization)
        case .fullHD: return String(localized: "1080p — Compatible", bundle: .appLocalization)
        case .quadHD: return String(localized: "2K (1440p) — HEVC", bundle: .appLocalization)
        case .ultraHD: return String(localized: "4K — HEVC", bundle: .appLocalization)
        }
    }
}

enum MirrorFrameRate: Int, CaseIterable {
    case standard = 30, smooth = 60

    var title: String { "\(rawValue) FPS" }
}

enum Settings {
    private static let defaults = UserDefaults.standard

    /// Name shown in the iOS Screen Mirroring list.
    static var receiverName: String {
        get {
            if let custom = defaults.string(forKey: "receiverName") { return custom }
            let host = Host.current().localizedName ?? "Mac"
            return "\(host) (TinyMirror)"
        }
        set { defaults.set(newValue, forKey: "receiverName") }
    }

    static var resolution: MirrorResolution {
        get { MirrorResolution(rawValue: defaults.integer(forKey: "resolution")) ?? .quadHD }
        set { defaults.set(newValue.rawValue, forKey: "resolution") }
    }

    static var frameRate: MirrorFrameRate {
        get { MirrorFrameRate(rawValue: defaults.integer(forKey: "frameRate")) ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: "frameRate") }
    }

    /// Whether the mirror window floats above other applications.
    static var alwaysOnTop: Bool {
        get { defaults.object(forKey: "alwaysOnTop") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "alwaysOnTop") }
    }

    /// Legacy single bonded BLE central identifier kept for migration compatibility.
    static var lastBluetoothHostID: UUID? {
        get { defaults.string(forKey: "lastBluetoothHostID").flatMap(UUID.init(uuidString:)) }
        set {
            if let newValue {
                defaults.set(newValue.uuidString, forKey: "lastBluetoothHostID")
            } else {
                defaults.removeObject(forKey: "lastBluetoothHostID")
            }
        }
    }

    /// Bonded BLE central identifiers keyed by AirPlay deviceID.
    static var bluetoothHostsByDeviceID: [String: UUID] {
        get {
            guard let raw = defaults.dictionary(forKey: "bluetoothHostsByDeviceID") as? [String: String] else {
                return [:]
            }
            var result: [String: UUID] = [:]
            for (deviceID, uuidString) in raw {
                let key = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty, let uuid = UUID(uuidString: uuidString) {
                    result[key] = uuid
                }
            }
            return result
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: "bluetoothHostsByDeviceID")
            } else {
                defaults.set(newValue.mapValues(\.uuidString), forKey: "bluetoothHostsByDeviceID")
            }
        }
    }
}
