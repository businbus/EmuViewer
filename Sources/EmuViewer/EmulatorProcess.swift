import Darwin
import Foundation
import os

/// One emulator that is running now, whoever started it.
struct RunningEmulator: Equatable, Identifiable {
    let deviceID: String
    let adbSerial: String? // Nil while the emulator is still starting.
    /// True for the emulators in this app's own folder: the ones this app, now or in an earlier run, started.
    let startedByThisApp: Bool

    var id: String { deviceID }
}

/// The emulator running in the background with its own window hidden. Its own window stays grey on
/// this Mac when the GPU is used, so this app shows the picture instead.
///
/// Waiting uses `Task.sleep(nanoseconds:)` on purpose: `Task.sleep(for:)` crashed the optimized app with
/// Swift 6.2.4 ("swift_task_dealloc"), while the same code passed in debug builds.
@MainActor
final class EmulatorProcess {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    /// The SDK can change while the app runs, because the user can pick another folder in the setup window.
    private static var sdk: URL { AndroidSDK.current.folder }
    private static let runningFolderInsideHome = "Library/Caches/TemporaryItems/avd/running"
    /// Android Studio looks for emulators in the real home folder and then opens them in its own tab, where closing
    /// the tab stops the emulator. Our emulators use this folder as their home, so Studio does not see them.
    private static let privateHome = home.appending(path: "Library/Application Support/EmuViewer/emulator-home")
    /// The private folder first, then the one used by emulators started by something else.
    private static let privateRunningFolder = privateHome.appending(path: runningFolderInsideHome)
    private static let runningFolders = [privateRunningFolder, home.appending(path: runningFolderInsideHome)]
    private static let consoleTokenName = ".emulator_console_auth_token"
    private static let logFile = home.appending(path: "Library/Logs/EmuViewer-emulator.log")
    private static let startTimeout = Duration.seconds(60)
    private static let stopTimeout = Duration.seconds(30)
    private static let checkInterval: UInt64 = 200_000_000 // Nanoseconds.
    private static let logger = Logger(subsystem: "local.emuviewer", category: "emulator")

    let grpcPort: Int
    let grpcToken: String // Secret: never log it.
    private let adbSerial: String
    private let processID: pid_t
    /// Nil if this run of the app did not start the emulator.
    private let launched: Process?
    /// True for an emulator that this app started, now or in an earlier run that ended without stopping it.
    /// Those are the ones in the private folder, so closing the window must stop them too.
    private let ownedByThisApp: Bool

    private init(processID: pid_t, launched: Process?, ownedByThisApp: Bool, grpcPort: Int, grpcToken: String, adbSerial: String) {
        self.processID = processID
        self.launched = launched
        self.ownedByThisApp = ownedByThisApp
        self.grpcPort = grpcPort
        self.grpcToken = grpcToken
        self.adbSerial = adbSerial
    }

    /// The emulator of this device if it is running and this app can talk to it. Nil if it is not running.
    static func attach(_ device: VirtualDevice) throws -> EmulatorProcess? {
        try findRunning(device, launched: nil)
    }

    /// With `headless` the emulator gets no window at all, so there is nothing to see until a window is opened for it.
    static func attachOrStart(_ device: VirtualDevice, headless: Bool = false) async throws -> EmulatorProcess {
        if let running = try findRunning(device, launched: nil) {
            return running
        }
        let launched = try launch(device, headless: headless)
        do {
            return try await waitUntilReady(device, launched)
        } catch {
            launched.terminate() // Also reached when the user quits while the emulator is starting.
            throw error
        }
    }

    /// The ids of the emulators that are running now, whether this app or something else started them.
    static func runningDeviceIDs() -> Set<String> {
        Set(runningEmulators().map(\.deviceID))
    }

    /// The emulators that are running now. If one device shows up in both folders, the one of this app wins.
    static func runningEmulators() -> [RunningEmulator] {
        var found: [String: RunningEmulator] = [:]
        for folder in runningFolders.reversed() {
            for emulator in runningEmulators(in: folder, startedByThisApp: folder == privateRunningFolder) {
                found[emulator.deviceID] = emulator
            }
        }
        return found.values.sorted { $0.deviceID < $1.deviceID }
    }

    /// The emulators described by the pid_NNN.ini files of one folder.
    static func runningEmulators(in folder: URL, startedByThisApp: Bool) -> [RunningEmulator] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] // No folder: none running.
        var emulators: [RunningEmulator] = []
        for file in files where file.pathExtension == "ini" {
            let name = file.deletingPathExtension().lastPathComponent
            guard let processID = pid_t(name.replacing("pid_", with: "")), kill(processID, 0) == 0 else {
                continue // Left behind by an emulator that has already stopped.
            }
            guard let details = try? PropertiesFile(file), let id = details["avd.id"] else {
                continue // Still being written by an emulator that is starting.
            }
            let serial = details["port.serial"].map { "emulator-\($0)" }
            emulators.append(RunningEmulator(deviceID: id, adbSerial: serial, startedByThisApp: startedByThisApp))
        }
        return emulators
    }

    /// Stops the emulator, unless something else started it.
    func stop() async {
        guard ownedByThisApp else {
            return // Intentional no-op: whoever started this emulator still owns it.
        }
        do {
            try Self.run("platform-tools/adb", ["-s", adbSerial, "emu", "kill"])
        } catch {
            Self.logger.error("Could not run adb: \(error.localizedDescription)")
            terminateProcess()
        }
        let deadline = ContinuousClock.now + Self.stopTimeout
        while isRunning && ContinuousClock.now < deadline {
            try? await Task.sleep(nanoseconds: Self.checkInterval)
        }
        if isRunning {
            Self.logger.error("The emulator did not stop in time, terminating it")
            terminateProcess()
        }
    }

    private var isRunning: Bool {
        if let launched {
            return launched.isRunning
        }
        return kill(processID, 0) == 0 // Started by an earlier run of the app, so it is not our child.
    }

    private func terminateProcess() {
        if let launched {
            launched.terminate()
            return
        }
        kill(processID, SIGTERM)
    }

    private static func launch(_ device: VirtualDevice, headless: Bool) throws -> Process {
        FileManager.default.createFile(atPath: logFile.path, contents: nil) // Starts a new log each time.
        var arguments = [
            "-avd", device.id,
            "-gpu", "host",
            headless ? "-no-window" : "-qt-hide-window",
            "-no-snapshot",
            "-grpc", String(try findFreePort()),
            "-grpc-use-token",
        ]
        if ClamshellState.isLidClosed() {
            // The Mac camera sends no pictures with the lid closed, which leaves the Android camera app stuck.
            logger.info("Lid is closed: using the emulator's own camera instead of the Mac camera")
            arguments += ["-camera-back", "emulated", "-camera-front", "emulated"]
        }
        try preparePrivateHome()
        return try run("emulator/emulator", arguments, environment: privateHomeEnvironment())
    }

    /// The emulator writes its own files under HOME, so it gets a folder of its own. The console token is shared
    /// with the real home, because `adb emu kill` reads the token from there and fails if the two differ.
    private static func preparePrivateHome() throws {
        let runningFolder = privateHome.appending(path: runningFolderInsideHome)
        try FileManager.default.createDirectory(at: runningFolder, withIntermediateDirectories: true)

        let privateToken = privateHome.appending(path: consoleTokenName)
        let realToken = home.appending(path: consoleTokenName)
        let alreadyLinked = (try? FileManager.default.destinationOfSymbolicLink(atPath: privateToken.path)) != nil
        guard !alreadyLinked else {
            return // Intentional no-op: linked by an earlier start.
        }
        guard FileManager.default.fileExists(atPath: realToken.path) else {
            logger.error("No console token in the real home yet, so stopping through adb may not work")
            return
        }
        try FileManager.default.createSymbolicLink(at: privateToken, withDestinationURL: realToken)
    }

    /// With a different HOME the emulator no longer finds the virtual devices and the SDK by itself.
    private static func privateHomeEnvironment() -> [String: String] {
        return [
            "HOME": privateHome.path,
            "ANDROID_AVD_HOME": home.appending(path: ".android/avd").path,
            "ANDROID_SDK_ROOT": sdk.path,
        ]
    }

    private static func waitUntilReady(_ device: VirtualDevice, _ launched: Process) async throws -> EmulatorProcess {
        let deadline = ContinuousClock.now + startTimeout
        while ContinuousClock.now < deadline {
            if let started = try findRunning(device, launched: launched) {
                return started
            }
            guard launched.isRunning else {
                throw AppError("emulator ปิดตัวเองระหว่างเปิด ดู log ที่ \(logFile.path)")
            }
            try await Task.sleep(nanoseconds: checkInterval)
        }
        throw AppError("emulator ไม่เปิดภายใน 60 วินาที ดู log ที่ \(logFile.path)")
    }

    /// Every running emulator describes itself in a pid_NNN.ini file. Returns nil if none matches.
    private static func findRunning(_ device: VirtualDevice, launched: Process?) throws -> EmulatorProcess? {
        for runningFolder in runningFolders {
            if let found = try findRunning(device, launched: launched, in: runningFolder) {
                return found
            }
        }
        return nil
    }

    private static func findRunning(_ device: VirtualDevice, launched: Process?, in runningFolder: URL) throws -> EmulatorProcess? {
        guard FileManager.default.fileExists(atPath: runningFolder.path) else {
            return nil
        }
        let files = try FileManager.default.contentsOfDirectory(at: runningFolder, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == "ini" {
            let name = file.deletingPathExtension().lastPathComponent
            guard let processID = pid_t(name.replacing("pid_", with: "")), kill(processID, 0) == 0 else {
                continue // Left behind by an emulator that has already stopped.
            }
            let details = try PropertiesFile(file)
            guard details["avd.id"] == device.id else {
                continue
            }
            if let port = Int(details["grpc.port"] ?? ""), let token = details["grpc.token"],
               let serial = details["port.serial"] {
                let ownedByThisApp = launched != nil || runningFolder == privateRunningFolder
                return EmulatorProcess(
                    processID: processID, launched: launched, ownedByThisApp: ownedByThisApp,
                    grpcPort: port, grpcToken: token, adbSerial: "emulator-\(serial)")
            }
            if launched == nil {
                throw AppError("\(device.displayName) เปิดอยู่แล้วจากที่อื่น ปิดตัวนั้นก่อนแล้วเปิดใหม่")
            }
            // Otherwise the emulator just started and is still writing this file: look again soon.
        }
        return nil
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String], environment: [String: String] = [:]) throws -> Process {
        let log = try FileHandle(forWritingTo: logFile)
        try log.seekToEnd()
        let process = Process()
        process.executableURL = sdk.appending(path: tool)
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        process.standardOutput = log
        process.standardError = log
        try process.run()
        return process
    }

    private static func findFreePort() throws -> Int {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else {
            throw AppError("หา port ว่างให้ emulator ไม่ได้")
        }
        defer { close(socket) }

        var address = sockaddr_in() // Port 0 asks the system for any free port.
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(socket, generic, length) == 0 && getsockname(socket, generic, &length) == 0
            }
        }
        guard result else {
            throw AppError("หา port ว่างให้ emulator ไม่ได้")
        }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}
