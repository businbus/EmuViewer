import Foundation

struct SpikeError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

/// An emulator that is already running. It describes itself in a pid_NNN.ini file.
struct RunningEmulator {
    let screenWidth: Int
    let screenHeight: Int
    let grpcPort: Int
    let grpcToken: String

    static func find() throws -> RunningEmulator {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folder = home.appending(path: "Library/Caches/TemporaryItems/avd/running")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)

        for file in files where file.pathExtension == "ini" {
            let details = try readProperties(file)
            guard let port = Int(details["grpc.port"] ?? ""), let token = details["grpc.token"] else {
                continue // Started by something else, with another way to sign in.
            }
            guard let avdFolder = details["avd.dir"] else {
                throw SpikeError("\(file.lastPathComponent) does not say where the AVD is")
            }
            let settings = try readProperties(URL(filePath: avdFolder).appending(path: "config.ini"))
            guard let width = Int(settings["hw.lcd.width"] ?? ""),
                  let height = Int(settings["hw.lcd.height"] ?? "") else {
                throw SpikeError("The AVD has no screen size")
            }
            return RunningEmulator(screenWidth: width, screenHeight: height, grpcPort: port, grpcToken: token)
        }
        throw SpikeError("No running emulator was started with -grpc-use-token")
    }

    private static func readProperties(_ file: URL) throws -> [String: String] {
        var properties: [String: String] = [:]
        let text = try String(contentsOf: file, encoding: .utf8)
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else {
                continue // Blank line or comment.
            }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            properties[key] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        return properties
    }
}
