import Foundation
import Testing
@testable import EmuViewer

@MainActor
struct RunningEmulatorTests {
    @Test func readsTheEmulatorsThatAreRunning() throws {
        let folder = try RunningFolder()
        try folder.add(processID: getpid(), settings: "avd.id=Phone\nport.serial=5554\ngrpc.port=8554\n")

        let found = EmulatorProcess.runningEmulators(in: folder.url, startedByThisApp: true)

        #expect(found == [RunningEmulator(deviceID: "Phone", adbSerial: "emulator-5554", startedByThisApp: true)])
    }

    @Test func skipsFilesLeftBehindByEmulatorsThatStopped() throws {
        let folder = try RunningFolder()
        try folder.add(processID: 999_999, settings: "avd.id=Gone\nport.serial=5556\n") // No such process.

        #expect(EmulatorProcess.runningEmulators(in: folder.url, startedByThisApp: true).isEmpty)
    }

    @Test func anEmulatorThatIsStillStartingHasNoSerialYet() throws {
        let folder = try RunningFolder()
        try folder.add(processID: getpid(), settings: "avd.id=Phone\n")

        let found = EmulatorProcess.runningEmulators(in: folder.url, startedByThisApp: false)

        #expect(found == [RunningEmulator(deviceID: "Phone", adbSerial: nil, startedByThisApp: false)])
    }

    @Test func aMissingFolderMeansNothingIsRunning() {
        #expect(EmulatorProcess.runningEmulators(in: URL(filePath: "/nonexistent/running"), startedByThisApp: true).isEmpty)
    }

    @Test func onlyEmulatorsOfThisAppCanBeControlled() {
        let device = VirtualDevice(id: "Phone", displayName: "Phone", screenWidth: 1080, screenHeight: 2400)
        let ours = fleetDevice(device, running: RunningEmulator(deviceID: "Phone", adbSerial: "emulator-5554", startedByThisApp: true))
        let theirs = fleetDevice(device, running: RunningEmulator(deviceID: "Phone", adbSerial: "emulator-5554", startedByThisApp: false))
        let stopped = fleetDevice(device, running: nil)

        #expect(ours.canBeControlled)
        #expect(!theirs.canBeControlled)
        #expect(!stopped.canBeControlled)
        #expect(ours.runningSummary == "emulator-5554, ไม่มีหน้าต่าง")
        #expect(theirs.runningSummary.contains("เปิดจากที่อื่น"))
    }

    private func fleetDevice(_ device: VirtualDevice, running: RunningEmulator?) -> FleetDevice {
        FleetDevice(device: device, androidName: "Android 10", running: running, isStarting: false, hasWindow: false)
    }
}

/// A temporary folder laid out like Library/Caches/TemporaryItems/avd/running.
private final class RunningFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "emuviewer-running-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func add(processID: pid_t, settings: String) throws {
        try settings.write(to: url.appending(path: "pid_\(processID).ini"), atomically: true, encoding: .utf8)
    }
}
