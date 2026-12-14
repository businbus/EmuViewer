import AppKit
import Testing
@testable import EmuViewer

/// Types into a real emulator and reads the text back with adb. Open the emulator with EmuViewer first, then:
/// `EMUVIEWER_LIVE_DEVICE=AGS6_API_29 swift test --filter LiveTypingTests`
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["EMUVIEWER_LIVE_DEVICE"] != nil))
struct LiveTypingTests {
    private static let digits = "20060123456789009876543210"
    private static let rounds = 20
    private static let keyCodes: [Character: UInt16] = [
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]

    @Test func digitsArriveUnchangedAndBackspaceRemovesThem() async throws {
        let id = try #require(ProcessInfo.processInfo.environment["EMUVIEWER_LIVE_DEVICE"])
        let device = try #require(try VirtualDevice.findAll().first { $0.id == id })
        let emulator = try await EmulatorProcess.attachOrStart(device)
        let log = FrameLog()
        let renderer = try ScreenRenderer(width: device.screenWidth, height: device.screenHeight, log: log)
        let connection = EmulatorConnection(port: emulator.grpcPort, token: emulator.grpcToken)
        let connected = Task { try await connection.run(renderer: renderer, log: log) }
        let view = DeviceScreenView(renderer: renderer, input: connection)

        _ = try adb("shell", "am", "start", "-a", "android.settings.APP_SEARCH_SETTINGS")
        try await Task.sleep(for: .seconds(3))

        for round in 1...Self.rounds {
            for digit in Self.digits {
                view.keyDown(with: try key(String(digit), code: try #require(Self.keyCodes[digit])))
                try await Task.sleep(for: .milliseconds(15)) // Much faster than a person types.
            }
            try await Task.sleep(for: .milliseconds(700))
            #expect(try typedText() == Self.digits, "Round \(round)")

            for _ in Self.digits {
                view.keyDown(with: try key("\u{7f}", code: 51))
                try await Task.sleep(for: .milliseconds(15))
            }
            try await Task.sleep(for: .milliseconds(700))
            #expect(try !typedText().contains(where: \.isNumber), "Backspace in round \(round)")
        }
        connected.cancel()
        _ = await connected.result
    }

    private func key(_ text: String, code: UInt16) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    /// The text in the first text field on the screen.
    private func typedText() throws -> String {
        let layout = try adb("exec-out", "uiautomator", "dump", "/dev/tty")
        let field = try #require(
            layout.firstMatch(of: /text="([^"]*)"[^>]*class="android.widget.EditText"/), "No text field on the screen")
        return String(field.1)
    }

    private func adb(_ arguments: String...) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Android/sdk/platform-tools/adb")
        process.arguments = ["-s", "emulator-5554"] + arguments
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
