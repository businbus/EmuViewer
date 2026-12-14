import Foundation
import Testing
@testable import EmuViewer

struct VirtualDeviceTests {
    @Test func readsDevicesFromTheirSettings() throws {
        let folder = try AVDFolder()
        try folder.add("B", settings: "avd.ini.displayname = Tablet\nhw.lcd.width = 800\nhw.lcd.height=1280\n")
        try folder.add("A", settings: "# comment\nhw.lcd.width = 1080\nhw.lcd.height = 2400\n")

        let devices = try VirtualDevice.findAll(in: folder.url)

        #expect(devices == [
            VirtualDevice(id: "A", displayName: "A", screenWidth: 1080, screenHeight: 2400),
            VirtualDevice(id: "B", displayName: "Tablet", screenWidth: 800, screenHeight: 1280),
        ])
    }

    @Test func missingScreenSizeIsReported() throws {
        let folder = try AVDFolder()
        try folder.add("A", settings: "hw.lcd.width = 1080\n")
        #expect(throws: AppError.self) { try VirtualDevice.findAll(in: folder.url) }
    }

    @Test func noFolderMeansNoDevices() throws {
        #expect(try VirtualDevice.findAll(in: URL(filePath: "/nonexistent/avd")).isEmpty)
    }
}

/// A temporary folder laid out like ~/.android/avd.
private final class AVDFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "emuviewer-test-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func add(_ id: String, settings: String) throws {
        let device = url.appending(path: "\(id).avd")
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        try settings.write(to: device.appending(path: "config.ini"), atomically: true, encoding: .utf8)
        try "path=\(device.path)\n".write(to: url.appending(path: "\(id).ini"), atomically: true, encoding: .utf8)
    }
}
