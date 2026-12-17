import Foundation

/// What sdkmanager printed, split into progress, plain text and the questions it waits for an answer to.
enum SDKManagerEvent: Sendable, Equatable {
    case output(String)
    /// The text since the last question, ending with the question itself, for example "Accept? (y/N):".
    case question(String)
    case exited(Int32)
}

/// Turns the raw bytes of sdkmanager into events. It prints progress with a carriage return, so one line changes
/// many times, and its questions end without a line break.
struct SDKManagerScanner {
    private static let maxQuestionLength = 200_000
    private var line = ""
    private var paragraph = ""

    mutating func feed(_ chunk: String) -> [SDKManagerEvent] {
        var events: [SDKManagerEvent] = []
        for character in chunk {
            guard character == "\n" || character == "\r" else {
                line.append(character)
                continue
            }
            events.append(contentsOf: finishLine(endedBy: character))
        }
        if Self.asksQuestion(line) {
            events.append(.question(paragraph + line))
            paragraph = ""
            line = ""
        }
        return events
    }

    private mutating func finishLine(endedBy end: Character) -> [SDKManagerEvent] {
        defer { line = "" }
        guard !line.isEmpty else {
            return []
        }
        if !Self.isProgress(line), end == "\n", paragraph.count < Self.maxQuestionLength {
            paragraph += line + "\n"
        }
        return [.output(line + "\n")]
    }

    private static func isProgress(_ line: String) -> Bool {
        line.hasPrefix("[") && line.contains("%")
    }

    private static func asksQuestion(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasSuffix("(y/N)?") || trimmed.hasSuffix("(y/N):") || trimmed.hasSuffix("(y/N)")
    }
}

/// A running sdkmanager (or anything that behaves like it, which is how the tests use it).
final class SDKManagerProcess: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let lock = NSLock()
    private var scanner = SDKManagerScanner()

    /// Writing an answer to a process that has just ended would otherwise kill the whole app with SIGPIPE.
    private static let ignoreBrokenPipes: Void = { signal(SIGPIPE, SIG_IGN) }()

    init(executable: URL, arguments: [String], environment: [String: String]) {
        _ = Self.ignoreBrokenPipes
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
    }

    /// Starts the process. The stream ends after the `exited` event.
    func start() -> AsyncStream<SDKManagerEvent> {
        AsyncStream { continuation in
            output.fileHandleForReading.readabilityHandler = { [self] handle in
                let data = handle.availableData
                guard !data.isEmpty else {
                    return // Intentional no-op: the end of the output is handled when the process exits.
                }
                for event in scan(String(decoding: data, as: UTF8.self)) {
                    continuation.yield(event)
                }
            }
            process.terminationHandler = { [self] finished in
                output.fileHandleForReading.readabilityHandler = nil
                let rest = output.fileHandleForReading.readDataToEndOfFile()
                for event in scan(String(decoding: rest, as: UTF8.self)) {
                    continuation.yield(event)
                }
                continuation.yield(.exited(finished.terminationStatus))
                continuation.finish()
            }
            do {
                try process.run()
            } catch {
                continuation.yield(.output("\(error.localizedDescription)\n"))
                continuation.yield(.exited(-1))
                continuation.finish()
            }
        }
    }

    private func scan(_ text: String) -> [SDKManagerEvent] {
        lock.lock()
        defer { lock.unlock() }
        return scanner.feed(text)
    }

    func answer(_ text: String) {
        try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8)) // A closed pipe means it already ended.
    }

    func terminate() {
        if process.isRunning {
            process.terminate()
        }
    }
}
