import Foundation

/// The print queues of this Mac. The app only uses queues that already exist, it does not create or change any.
enum MacPrinters {
    private static let listTool = URL(filePath: "/usr/bin/lpstat")
    private static let printTool = URL(filePath: "/usr/bin/lp")
    private static let timeout: TimeInterval = 30

    static func queues() async throws -> [String] {
        // The C locale keeps the words this reads in English.
        let result = try await CommandRunner.run(listTool, ["-v"], environment: ["LC_ALL": "C"], timeout: timeout)
        return queues(in: result.output)
    }

    /// Reads the lines like `device for POS80: usb://Printer/POS-80`.
    static func queues(in output: String) -> [String] {
        let prefix = "device for "
        return output.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.hasPrefix(prefix), let colon = line.firstIndex(of: ":") else {
                return nil
            }
            return String(line[line.index(line.startIndex, offsetBy: prefix.count)..<colon])
        }
    }

    /// Sends the data to the queue without changing it.
    static func send(_ data: Data, to queue: String) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "emuviewer-receipt-\(UUID().uuidString).bin")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) } // lp keeps its own copy. A leftover is harmless.
        let result = try await CommandRunner.run(printTool, ["-d", queue, "-o", "raw", file.path], timeout: timeout)
        guard result.status == 0 else {
            throw AppError(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
