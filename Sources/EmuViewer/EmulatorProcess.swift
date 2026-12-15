import Darwin
import Foundation
import os

/// The emulator running in the background with its own window hidden. Its own window stays grey on
/// this Mac when the GPU is used, so this app shows the picture instead.
///
/// Waiting uses `Task.sleep(nanoseconds:)` on purpose: `Task.sleep(for:)` crashed the optimized app with
/// Swift 6.2.4 ("swift_task_dealloc"), while the same code passed in debug builds.
@MainActor
final class EmulatorProcess {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let sdk = home.appending(path: "Library/Android/sdk")
    private static let runningFolder = home.appending(path: "Library/Caches/TemporaryItems/avd/running")
    private static let logFile = home.appending(path: "Library/Logs/EmuViewer-emulator.log")
    private static let startTimeout = Duration.seconds(60)
    private static let stopTimeout = Duration.seconds(30)
    private static let checkInterval: UInt64 = 200_000_000 // Nanoseconds.
    private static let logger = Logger(subsystem: "local.emuviewer", category: "emulator")

    let grpcPort: Int
    let grpcToken: String // Secret: never log it.
    private let adbSerial: String
    private let processID: pid_t
    /// Nil if something else started this emulator.
    private let launched: Process?

    private init(processID: pid_t, launched: Process?, grpcPort: Int, grpcToken: String, adbSerial: String) {
        self.processID = processID
        self.launched = launched
        self.grpcPort = grpcPort
        self.grpcToken = grpcToken
        self.adbSerial = adbSerial
    }

    static func attachOrStart(_ device: VirtualDevice) async throws -> EmulatorProcess {
        if let running = try findRunning(device, launched: nil) {
            return running
        }
        let launched = try launch(device)
        do {
            return try await waitUntilReady(device, launched)
        } catch {
            launched.terminate() // Also reached when the user quits while the emulator is starting.
            throw error
        }
    }

    /// Stops the emulator, unless something else started it.
    func stop() async {
        guard let launched else {
            return // Intentional no-op: whoever started this emulator still owns it.
        }
        do {
            try Self.run("platform-tools/adb", ["-s", adbSerial, "emu", "kill"])
        } catch {
            Self.logger.error("Could not run adb: \(error.localizedDescription)")
            launched.terminate()
        }
        let deadline = ContinuousClock.now + Self.stopTimeout
        while launched.isRunning && ContinuousClock.now < deadline {
            try? await Task.sleep(nanoseconds: Self.checkInterval)
        }
        if launched.isRunning {
            Self.logger.error("The emulator did not stop in time, terminating it")
            launched.terminate()
        }
    }

    private static func launch(_ device: VirtualDevice) throws -> Process {
        FileManager.default.createFile(atPath: logFile.path, contents: nil) // Starts a new log each time.
        var arguments = [
            "-avd", device.id,
            "-gpu", "host",
            "-qt-hide-window",
            "-no-snapshot",
            "-grpc", String(try findFreePort()),
            "-grpc-use-token",
        ]
        if ClamshellState.isLidClosed() {
            // The Mac camera sends no pictures with the lid closed, which leaves the Android camera app stuck.
            logger.info("Lid is closed: using the emulator's own camera instead of the Mac camera")
            arguments += ["-camera-back", "emulated", "-camera-front", "emulated"]
        }
        return try run("emulator/emulator", arguments)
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
                return EmulatorProcess(
                    processID: processID, launched: launched,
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
    private static func run(_ tool: String, _ arguments: [String]) throws -> Process {
        let log = try FileHandle(forWritingTo: logFile)
        try log.seekToEnd()
        let process = Process()
        process.executableURL = sdk.appending(path: tool)
        process.arguments = arguments
        process.standardOutput = log
        process.standardError = log
        try process.run()
        return process
    }

    private static func findFreePort() throws -> Int {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else {
            throw AppError("หาพอร์ตว่างให้ emulator ไม่ได้")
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
            throw AppError("หาพอร์ตว่างให้ emulator ไม่ได้")
        }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}
