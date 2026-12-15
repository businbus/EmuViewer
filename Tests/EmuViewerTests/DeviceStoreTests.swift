import Foundation
import Testing
@testable import EmuViewer

/// A folder for AVDs and a fake SDK, both in a temporary place. These tests never touch ~/.android.
private struct Workspace {
    let root: URL
    let avdFolder: URL
    let sdkFolder: URL
    let image = InstalledAndroid(id: "android-29/default/arm64-v8a", api: 29, hasGooglePlay: false)

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "EmuViewerTests-\(UUID().uuidString)")
        avdFolder = root.appending(path: "avd")
        sdkFolder = root.appending(path: "sdk")
        try FileManager.default.createDirectory(at: avdFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: sdkFolder.appending(path: "system-images/android-29/default/arm64-v8a"), withIntermediateDirectories: true)
    }

    @MainActor
    func store(running: Set<String> = []) -> DeviceStore {
        DeviceStore(folder: avdFolder, sdkFolder: sdkFolder, runningIDs: { running })
    }

    func settings(name: String = "My Tablet") -> DeviceSettings {
        DeviceSettings(
            displayName: name, width: 2560, height: 1600, dpi: 320, refreshRate: 120, ramMB: 4096, cpuCores: 4,
            frontCamera: "emulated", backCamera: "none", androidImageID: image.id, storageGB: 6)
    }

    func config(of id: String) throws -> PropertiesFile {
        try PropertiesFile(avdFolder.appending(path: "\(id).avd/config.ini"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor
struct DeviceStoreTests {
    @Test func createWritesThePointerAndTheSettings() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }

        let id = try workspace.store().create(workspace.settings(), image: workspace.image)

        #expect(id == "My_Tablet")
        let config = try workspace.config(of: id)
        #expect(config["avd.ini.displayname"] == "My Tablet")
        #expect(config["hw.lcd.width"] == "2560")
        #expect(config["hw.lcd.height"] == "1600")
        #expect(config["hw.lcd.density"] == "320")
        #expect(config["hw.lcd.vsync"] == "120")
        #expect(config["hw.ramSize"] == "4096")
        #expect(config["hw.camera.back"] == "none")
        #expect(config["hw.initialOrientation"] == "landscape")
        #expect(config["skin.name"] == "2560x1600")
        #expect(config["image.sysdir.1"] == "system-images/android-29/default/arm64-v8a/")
        #expect(config["target"] == "android-29")
        #expect(config["disk.dataPartition.size"] == "6442450944")

        let devices = try VirtualDevice.findAll(in: workspace.avdFolder)
        #expect(devices.map(\.id) == ["My_Tablet"])
        #expect(devices.first?.screenWidth == 2560)
    }

    @Test func sameNameGetsANumberAndThaiOnlyNamesStillWork() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let store = workspace.store()

        let first = try store.create(workspace.settings(), image: workspace.image)
        let second = try store.create(workspace.settings(), image: workspace.image)
        let thai = try store.create(workspace.settings(name: "แท็บเล็ต"), image: workspace.image)

        #expect([first, second, thai] == ["My_Tablet", "My_Tablet_2", "Device"])
    }

    @Test func createRefusesBadNumbersAndMissingAndroid() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        var tooSmall = workspace.settings()
        tooSmall.width = 10
        let missing = InstalledAndroid(id: "android-99/default/arm64-v8a", api: 99, hasGooglePlay: false)

        #expect(throws: AppError.self) { try workspace.store().create(tooSmall, image: workspace.image) }
        #expect(throws: AppError.self) { try workspace.store().create(workspace.settings(), image: missing) }
        #expect(try VirtualDevice.findAll(in: workspace.avdFolder).isEmpty)
    }

    @Test func updateChangesOnlyTheFormKeys() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let store = workspace.store()
        let id = try store.create(workspace.settings(), image: workspace.image)
        let configFile = workspace.avdFolder.appending(path: "\(id).avd/config.ini")
        let original = try String(contentsOf: configFile, encoding: .utf8)
        try ("# kept\ncustom.key = keep me\n" + original).write(to: configFile, atomically: true, encoding: .utf8)

        var changed = workspace.settings(name: "Renamed")
        changed.width = 800
        changed.height = 1280
        changed.refreshRate = 60
        try store.update(id: id, changed)

        let text = try String(contentsOf: configFile, encoding: .utf8)
        #expect(text.hasPrefix("# kept\ncustom.key = keep me\n"))
        let config = try workspace.config(of: id)
        #expect(config["avd.ini.displayname"] == "Renamed")
        #expect(config["hw.lcd.width"] == "800")
        #expect(config["hw.lcd.vsync"] == "60")
        #expect(config["hw.initialOrientation"] == "portrait")
        #expect(config["skin.name"] == "800x1280")
        #expect(config["image.sysdir.1"] == "system-images/android-29/default/arm64-v8a/")
    }

    @Test func deleteRemovesBothAndLeavesOthersAlone() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let store = workspace.store()
        let doomed = try store.create(workspace.settings(name: "Doomed"), image: workspace.image)
        let kept = try store.create(workspace.settings(name: "Kept"), image: workspace.image)

        try store.delete(id: doomed)

        #expect(try VirtualDevice.findAll(in: workspace.avdFolder).map(\.id) == [kept])
        #expect(!FileManager.default.fileExists(atPath: workspace.avdFolder.appending(path: "\(doomed).avd").path))
    }

    @Test func aRunningDeviceCannotBeChangedOrDeleted() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let id = try workspace.store().create(workspace.settings(), image: workspace.image)
        let busyStore = workspace.store(running: [id])

        #expect(throws: AppError.self) { try busyStore.update(id: id, workspace.settings(name: "Nope")) }
        #expect(throws: AppError.self) { try busyStore.delete(id: id) }

        #expect(try workspace.config(of: id)["avd.ini.displayname"] == "My Tablet")
    }

    @Test func deleteRefusesAFolderOutsideTheAvdFolder() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let outside = workspace.root.appending(path: "important.avd")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try "path=\(outside.path)\n".write(
            to: workspace.avdFolder.appending(path: "Sneaky.ini"), atomically: true, encoding: .utf8)

        #expect(throws: AppError.self) { try workspace.store().delete(id: "Sneaky") }
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }

    @Test func folderNamesAreAsciiAndNeverEmpty() {
        #expect(DeviceStore.folderName(from: "Pixel 7 (Android 14)") == "Pixel_7_Android_14")
        #expect(DeviceStore.folderName(from: "  ") == "Device")
        #expect(DeviceStore.folderName(from: "../etc") == "etc")
    }
}

struct PropertiesDocumentTests {
    @Test func setsExistingKeysAddsMissingOnesAndKeepsTheRest() {
        var document = PropertiesDocument(text: "# comment\na = 1\nb=2\n")

        document.set("a", to: "10")
        document.set("b", to: "20")
        document.set("c", to: "30")

        #expect(document.text == "# comment\na = 10\nb = 20\nc = 30\n")
        #expect(document.value(for: "b") == "20")
        #expect(document.value(for: "missing") == nil)
    }
}
