import Foundation

/// The settings of an emulator that the device list and the form show, read from its config.ini.
struct DeviceDetails: Hashable {
    let densityDPI: Int
    let refreshRate: Int // Hz, from hw.lcd.vsync.
    let ramMB: Int
    let cpuCores: Int
    let storageBytes: Int
    let androidAPI: Int?
    let frontCamera: String
    let backCamera: String

    init(settings: PropertiesFile) {
        densityDPI = Int(settings["hw.lcd.density"] ?? "") ?? 160
        refreshRate = Int(settings["hw.lcd.vsync"] ?? "") ?? DeviceSettings.defaultRefreshRate
        ramMB = Int(settings["hw.ramSize"] ?? "") ?? 2048
        cpuCores = Int(settings["hw.cpu.ncore"] ?? "") ?? 2
        storageBytes = Int(settings["disk.dataPartition.size"] ?? "") ?? 0
        androidAPI = Self.apiLevel(settings["target"])
        frontCamera = settings["hw.camera.front"] ?? "none"
        backCamera = settings["hw.camera.back"] ?? "none"
    }

    var ramGB: Int {
        ramMB / 1024
    }

    var storageGB: Int {
        storageBytes / 1_073_741_824
    }

    /// "target = android-29" or "android-37.0" gives 29 or 37.
    private static func apiLevel(_ target: String?) -> Int? {
        guard let target else {
            return nil
        }
        let number = target.replacing("android-", with: "")
        let wholePart = number.split(separator: ".").first ?? ""
        return Int(wholePart)
    }
}

extension VirtualDevice {
    /// Reads config.ini again for the extra settings. VirtualDevice itself only keeps what opening a window needs.
    func readDetails() throws -> DeviceDetails {
        let pointerFile = Self.folder.appending(path: "\(id).ini")
        guard let deviceFolder = try PropertiesFile(pointerFile)["path"] else {
            throw AppError("file \(pointerFile.path) ไม่ได้บอกที่อยู่ของ emulator")
        }
        let settings = try PropertiesFile(URL(filePath: deviceFolder).appending(path: "config.ini"))
        return DeviceDetails(settings: settings)
    }
}

/// The Android version names for the API levels, because the settings only hold the level.
enum AndroidRelease {
    private static let versions = [
        21: "5.0", 22: "5.1", 23: "6", 24: "7", 25: "7.1", 26: "8", 27: "8.1", 28: "9", 29: "10", 30: "11", 31: "12", 32: "12L", 33: "13", 34: "14", 35: "15", 36: "16", 37: "17",
    ]

    /// "Android 17", for places where there is not enough room for the API level.
    static func shortName(api: Int?) -> String {
        guard let api, let version = versions[api] else {
            return api.map { "API \($0)" } ?? ""
        }
        return "Android \(version)"
    }

    static func name(api: Int?) -> String {
        guard let api else {
            return "ไม่ทราบเวอร์ชัน"
        }
        guard let version = versions[api] else {
            return "API \(api)"
        }
        return "Android \(version) (API \(api))"
    }
}

/// How large the layout looks to an app, in dp. The same math as Android: px × 160 / dpi.
enum ScreenLayout {
    static func description(width: Int, height: Int, dpi: Int) -> String {
        guard width > 0, height > 0, dpi > 0 else {
            return "-"
        }
        let widthDP = width * 160 / dpi
        let heightDP = height * 160 / dpi
        return "\(widthDP)×\(heightDP) dp (sw\(min(widthDP, heightDP))dp)"
    }
}
