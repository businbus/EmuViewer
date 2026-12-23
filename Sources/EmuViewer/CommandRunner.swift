import Foundation

/// What a command line tool printed and how it ended.
struct CommandResult: Sendable {
    let status: Int32
    let output: String
}

/// Runs a short command without blocking the main thread, and stops it if it takes too long.
enum CommandRunner {
    static func run(
        _ tool: URL, _ arguments: [String], environment: [String: String] = [:], timeout: TimeInterval
    ) async throws -> CommandResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                do {
                    continuation.resume(returning: try runAndWait(tool, arguments, environment, timeout))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func runAndWait(
        _ tool: URL, _ arguments: [String], _ environment: [String: String], _ timeout: TimeInterval
    ) throws -> CommandResult {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()

        let tooSlow = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: tooSlow)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        tooSlow.cancel()

        guard process.terminationReason == .exit else {
            throw AppError("\(tool.lastPathComponent) ไม่ตอบภายใน \(Int(timeout)) วินาที")
        }
        return CommandResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}
