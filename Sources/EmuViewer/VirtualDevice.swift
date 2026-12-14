import Foundation

/// An emulator created in Android Studio (an AVD), with the screen size from its own settings.
struct VirtualDevice: Identifiable, Hashable, Codable {
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".android/avd")

    let id: String
    let displayName: String
    let screenWidth: Int
    let screenHeight: Int

    static func findAll(in folder: URL = folder) throws -> [VirtualDevice] {
        guard FileManager.default.fileExists(atPath: folder.path) else {
            return [] // No AVD has ever been created on this Mac.
        }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let pointerFiles = files.filter { $0.pathExtension == "ini" }
        let devices = try pointerFiles.map { try VirtualDevice(pointerFile: $0) }
        return devices.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// NAME.ini only points to the device's folder. The settings are in config.ini in that folder.
    private init(pointerFile: URL) throws {
        id = pointerFile.deletingPathExtension().lastPathComponent
        guard let folder = try PropertiesFile(pointerFile)["path"] else {
            throw AppError("ไฟล์ \(pointerFile.path) ไม่ได้บอกที่อยู่ของ emulator")
        }
        let settings = try PropertiesFile(URL(filePath: folder).appending(path: "config.ini"))
        displayName = settings["avd.ini.displayname"] ?? id
        screenWidth = try Self.readSize(settings, "hw.lcd.width", id)
        screenHeight = try Self.readSize(settings, "hw.lcd.height", id)
    }

    init(id: String, displayName: String, screenWidth: Int, screenHeight: Int) {
        self.id = id
        self.displayName = displayName
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
    }

    private static func readSize(_ settings: PropertiesFile, _ key: String, _ id: String) throws -> Int {
        guard let size = Int(settings[key] ?? ""), size > 0 else {
            throw AppError("emulator \(id) ไม่ได้ตั้งค่า \(key) ใน config.ini")
        }
        return size
    }
}
