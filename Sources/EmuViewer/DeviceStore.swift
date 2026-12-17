import Foundation
import os

/// Makes, changes and deletes the emulators (AVDs) in the folder that Android Studio uses too.
///
/// An emulator is two things: `NAME.ini` beside the folder, which only points to it, and `NAME.avd/config.ini`,
/// which holds the settings. Only the keys that the form knows are written. Everything else in an existing
/// config.ini stays as it is.
@MainActor
struct DeviceStore {
    private static let logger = Logger(subsystem: "local.emuviewer", category: "devices")

    let folder: URL
    let sdkFolder: URL
    /// The ids of the emulators that are running now. A running emulator must not be changed or deleted.
    let runningIDs: () -> Set<String>

    static func standard(runningIDs: @escaping () -> Set<String>) -> DeviceStore {
        DeviceStore(folder: VirtualDevice.folder, sdkFolder: AndroidSDK.current.folder, runningIDs: runningIDs)
    }

    // MARK: Create

    /// Returns the id of the new emulator.
    func create(_ settings: DeviceSettings, image: InstalledAndroid) throws -> String {
        if let problem = settings.problem {
            throw AppError(problem)
        }
        let imageFolder = sdkFolder.appending(path: "system-images/\(image.id)")
        guard FileManager.default.fileExists(atPath: imageFolder.path) else {
            throw AppError("ไม่พบ \(image.label) ใน SDK ลองเลือก Android ตัวอื่น")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let id = try uniqueID(for: settings.displayName)
        let deviceFolder = folder.appending(path: "\(id).avd")
        let pointerFile = folder.appending(path: "\(id).ini")
        do {
            try FileManager.default.createDirectory(at: deviceFolder, withIntermediateDirectories: false)
            try newConfig(settings, image: image).write(to: deviceFolder.appending(path: "config.ini"), atomically: true, encoding: .utf8)
            // The pointer file comes last, so a device that failed half way never shows in a list.
            try pointerText(id: id, image: image).write(to: pointerFile, atomically: true, encoding: .utf8)
        } catch {
            Self.logger.error("Could not make \(id): \(error.localizedDescription), cleaning up")
            try? FileManager.default.removeItem(at: deviceFolder)
            try? FileManager.default.removeItem(at: pointerFile)
            throw AppError("สร้างอุปกรณ์ไม่สำเร็จ: \(error.localizedDescription)")
        }
        return id
    }

    private func newConfig(_ settings: DeviceSettings, image: InstalledAndroid) -> String {
        var config = PropertiesDocument(text: NewDeviceTemplate.configText)
        config.set("PlayStore.enabled", to: image.hasGooglePlay ? "yes" : "no")
        config.set("abi.type", to: image.abi)
        config.set("hw.cpu.arch", to: Self.cpuArchitecture(forABI: image.abi))
        config.set("image.sysdir.1", to: "system-images/\(image.id)/")
        config.set("tag.id", to: image.tag)
        config.set("tag.ids", to: image.tag)
        config.set("tag.display", to: Self.tagName(image.tag))
        config.set("tag.displaynames", to: Self.tagName(image.tag))
        config.set("target", to: image.versionFolder)
        config.set("disk.dataPartition.size", to: String(settings.storageGB * 1_073_741_824))
        applyDeviceSettings(settings, to: &config)
        return config.text
    }

    private func pointerText(id: String, image: InstalledAndroid) -> String {
        let deviceFolder = folder.appending(path: "\(id).avd")
        return """
            avd.ini.encoding=UTF-8
            path=\(deviceFolder.path)
            path.rel=avd/\(id).avd
            target=\(image.versionFolder)

            """
    }

    private static func cpuArchitecture(forABI abi: String) -> String {
        switch abi {
        case "arm64-v8a": "arm64"
        case "armeabi-v7a": "arm"
        default: abi // x86 and x86_64 are named the same way.
        }
    }

    private static func tagName(_ tag: String) -> String {
        switch tag {
        case "default": "Default Android System Image"
        case "google_apis": "Google APIs"
        case "google_apis_playstore": "Google Play"
        default: tag
        }
    }

    /// The folder name has to be plain ASCII and not used yet. The name that people read is kept in config.ini.
    private func uniqueID(for displayName: String) throws -> String {
        let base = Self.folderName(from: displayName)
        for number in 1...99 {
            let id = number == 1 ? base : "\(base)_\(number)"
            let isTaken = FileManager.default.fileExists(atPath: folder.appending(path: "\(id).ini").path)
                || FileManager.default.fileExists(atPath: folder.appending(path: "\(id).avd").path)
            if !isTaken {
                return id
            }
        }
        throw AppError("มีอุปกรณ์ชื่อ \(base) เต็มแล้ว ลองตั้งชื่ออื่น")
    }

    static func folderName(from displayName: String) -> String {
        var name = ""
        for character in displayName.unicodeScalars {
            let isPlain = character.isASCII && (CharacterSet.alphanumerics.contains(character) || character == "-" || character == "_")
            name.append(isPlain ? Character(character) : "_")
        }
        while name.contains("__") {
            name = name.replacing("__", with: "_")
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return name.isEmpty ? "Device" : name
    }

    // MARK: Update

    func update(id: String, _ settings: DeviceSettings) throws {
        try refuseIfRunning(id, doing: "แก้ไข")
        if let problem = settings.problem {
            throw AppError(problem)
        }
        let configFile = try deviceFolder(of: id).appending(path: "config.ini")
        let text: String
        do {
            text = try String(contentsOf: configFile, encoding: .utf8)
        } catch {
            throw AppError("อ่าน config.ini ของ \(id) ไม่ได้: \(error.localizedDescription)")
        }
        var config = PropertiesDocument(text: text)
        applyDeviceSettings(settings, to: &config)
        do {
            try config.text.write(to: configFile, atomically: true, encoding: .utf8)
        } catch {
            throw AppError("บันทึก config.ini ของ \(id) ไม่ได้: \(error.localizedDescription)")
        }
    }

    /// The keys that the form can change, for both a new device and an existing one.
    private func applyDeviceSettings(_ settings: DeviceSettings, to config: inout PropertiesDocument) {
        config.set("avd.ini.displayname", to: settings.displayName.trimmingCharacters(in: .whitespaces))
        config.set("hw.lcd.width", to: String(settings.width))
        config.set("hw.lcd.height", to: String(settings.height))
        config.set("hw.lcd.density", to: String(settings.dpi))
        config.set("hw.lcd.vsync", to: String(settings.refreshRate))
        config.set("hw.ramSize", to: String(settings.ramMB))
        config.set("hw.cpu.ncore", to: String(settings.cpuCores))
        config.set("hw.camera.front", to: settings.frontCamera)
        config.set("hw.camera.back", to: settings.backCamera)
        config.set("hw.initialOrientation", to: settings.width > settings.height ? "landscape" : "portrait")
        if isSizeNamedSkin(config.value(for: "skin.name")) {
            config.set("skin.name", to: "\(settings.width)x\(settings.height)")
            config.set("skin.path", to: "\(settings.width)x\(settings.height)")
        }
    }

    /// A skin that is only a size, like "1200x1920", has to follow the size. A real skin (a phone frame) is left alone.
    private func isSizeNamedSkin(_ name: String?) -> Bool {
        guard let name else {
            return false
        }
        let parts = name.split(separator: "x")
        return parts.count == 2 && parts.allSatisfy { Int($0) != nil }
    }

    // MARK: Delete

    func delete(id: String) throws {
        try refuseIfRunning(id, doing: "ลบ")
        let deviceFolder = try deviceFolder(of: id)
        let pointerFile = folder.appending(path: "\(id).ini")
        do {
            if FileManager.default.fileExists(atPath: deviceFolder.path) {
                try FileManager.default.removeItem(at: deviceFolder)
            }
            try FileManager.default.removeItem(at: pointerFile)
        } catch {
            throw AppError("ลบ \(id) ไม่สำเร็จ: \(error.localizedDescription)")
        }
    }

    // MARK: Checks

    private func refuseIfRunning(_ id: String, doing action: String) throws {
        if runningIDs().contains(id) {
            throw AppError("\(action)ไม่ได้ เพราะ \(id) เปิดอยู่ ปิดก่อนแล้วลองใหม่")
        }
    }

    /// The emulator's folder, taken from its pointer file. It must be inside the AVD folder and end in .avd,
    /// because a wrong path here would delete or change something that is not an emulator.
    private func deviceFolder(of id: String) throws -> URL {
        guard !id.isEmpty, !id.contains("/"), !id.contains("..") else {
            throw AppError("ชื่ออุปกรณ์ \(id) ไม่ถูกต้อง")
        }
        let pointerFile = folder.appending(path: "\(id).ini")
        guard let path = try PropertiesFile(pointerFile)["path"] else {
            throw AppError("file \(pointerFile.path) ไม่ได้บอกที่อยู่ของ emulator")
        }
        let deviceFolder = URL(filePath: path).standardizedFileURL
        let insideFolder = deviceFolder.path.hasPrefix(folder.standardizedFileURL.path + "/")
        guard insideFolder, deviceFolder.pathExtension == "avd" else {
            throw AppError("ที่เก็บของ \(id) อยู่นอกโฟลเดอร์ AVD (\(deviceFolder.path)) จึงไม่แตะ")
        }
        return deviceFolder
    }
}

/// The emulators of this Mac, shared by every window. Windows watch `changeCount` to know when to reload.
@MainActor
@Observable
final class DeviceCatalog {
    private(set) var changeCount = 0
    /// Made again for every change, because the user can pick another SDK folder while the app runs.
    @ObservationIgnored private let makeStore: () -> DeviceStore

    init(makeStore: @escaping () -> DeviceStore = { .standard(runningIDs: { EmulatorProcess.runningDeviceIDs() }) }) {
        self.makeStore = makeStore
    }

    private var store: DeviceStore { makeStore() }

    func create(_ settings: DeviceSettings, image: InstalledAndroid) throws {
        _ = try store.create(settings, image: image)
        changeCount += 1
    }

    func update(id: String, _ settings: DeviceSettings) throws {
        try store.update(id: id, settings)
        changeCount += 1
    }

    func delete(id: String) throws {
        try store.delete(id: id)
        changeCount += 1
    }
}
