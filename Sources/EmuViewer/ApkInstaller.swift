import Foundation
import Observation

/// What the screen of a device shows about dropped APK files.
enum ApkState: Equatable {
    case idle
    case installing(file: String, number: Int, of: Int)
    case done(file: String)
    case failed(file: String, reason: String, code: String?)
}

/// Turns what `adb install` printed into a sentence the user can act on.
enum AdbInstallMessage {
    /// The code in `Failure [INSTALL_FAILED_...: details]`, if adb printed one.
    static func failureCode(in output: String) -> String? {
        guard let start = output.range(of: "Failure [") else {
            return nil
        }
        let rest = output[start.upperBound...]
        let code = rest.prefix { $0 != ":" && $0 != "]" }
        return code.isEmpty ? nil : String(code)
    }

    static func isSuccess(_ output: String) -> Bool {
        output.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == "Success" }
    }

    /// The reason in Thai. It always says that the app that was there before is untouched.
    static func reason(for output: String) -> String {
        guard let code = failureCode(in: output) else {
            return "adb ติดตั้งไม่สำเร็จ แอปเดิมและข้อมูลยังอยู่"
        }
        return reason(forCode: code)
    }

    static func reason(forCode code: String) -> String {
        switch code {
        case "INSTALL_FAILED_VERSION_DOWNGRADE":
            return "ในเครื่องมีเวอร์ชันที่ใหม่กว่านี้อยู่แล้ว แอปเดิมและข้อมูลยังอยู่"
        case "INSTALL_FAILED_UPDATE_INCOMPATIBLE", "INSTALL_PARSE_FAILED_INCONSISTENT_CERTIFICATES":
            return "ลายเซ็นไม่ตรงกับแอปที่ติดตั้งอยู่ ถอนแอปเดิมก่อนจึงจะลงได้ แต่ข้อมูลของแอปจะหาย จึงไม่ได้ถอนให้"
        case "INSTALL_FAILED_NO_MATCHING_ABIS":
            return "แอปนี้ไม่รองรับ arm64 ซึ่งเป็นแบบของ emulator เครื่องนี้"
        case "INSTALL_FAILED_OLDER_SDK":
            return "แอปนี้ต้องใช้ Android ใหม่กว่าที่ลงในเครื่องนี้"
        case "INSTALL_FAILED_INSUFFICIENT_STORAGE":
            return "พื้นที่เก็บข้อมูลในเครื่องไม่พอ"
        case "INSTALL_FAILED_MISSING_SPLIT":
            return "แอปนี้แบ่งเป็นหลายไฟล์ (split APK) ซึ่งยังไม่รองรับ"
        case "INSTALL_PARSE_FAILED_NOT_APK", "INSTALL_PARSE_FAILED_NO_CERTIFICATES", "INSTALL_PARSE_FAILED_MANIFEST_MALFORMED":
            return "ไฟล์นี้เสียหรือไม่ใช่ APK ที่ติดตั้งได้"
        default:
            return "ติดตั้งไม่สำเร็จ แอปเดิมและข้อมูลยังอยู่"
        }
    }
}

/// Installs the APK files that were dropped on the screen of one device, one after another.
@MainActor
@Observable
final class ApkInstaller {
    typealias Run = @Sendable (_ adb: URL, _ arguments: [String]) async throws -> (status: Int32, output: String)

    private(set) var state: ApkState = .idle

    private let adb: URL
    private let run: Run

    init(adb: URL = AndroidSDK.current.folder.appending(path: "platform-tools/adb"), run: @escaping Run = AdbRunner.run) {
        self.adb = adb
        self.run = run
    }

    var isInstalling: Bool {
        if case .installing = state {
            return true
        }
        return false
    }

    func dismiss() {
        guard !isInstalling else {
            return // Intentional no-op: the message goes away by itself when the install ends.
        }
        state = .idle
    }

    /// - Parameter serial: The adb name of the device, such as `emulator-5554`. Nil while it is still starting.
    /// - Returns: False when the files are not taken: an install is already running.
    @discardableResult
    func install(_ files: [URL], serial: String?) async -> Bool {
        guard !isInstalling, let first = files.first else {
            return false
        }
        let apks = files.filter { $0.pathExtension.lowercased() == "apk" }
        guard !apks.isEmpty else {
            state = .failed(file: first.lastPathComponent, reason: "ยังไม่รองรับไฟล์ประเภทนี้ ใช้ได้เฉพาะไฟล์ .apk", code: nil)
            return true
        }
        guard let serial else {
            state = .failed(file: first.lastPathComponent, reason: "เครื่องยังเปิดไม่เสร็จ รอให้เห็นหน้าจอก่อน", code: nil)
            return true
        }
        guard FileManager.default.isExecutableFile(atPath: adb.path) else {
            state = .failed(file: first.lastPathComponent, reason: "ไม่เจอ adb ติดตั้ง Platform-Tools ก่อน", code: nil)
            return true
        }
        await installOneByOne(apks, serial: serial)
        return true
    }

    private func installOneByOne(_ apks: [URL], serial: String) async {
        for (index, apk) in apks.enumerated() {
            let name = apk.lastPathComponent
            state = .installing(file: name, number: index + 1, of: apks.count)
            let output: String
            do {
                // -r keeps the data of an app that is already there.
                output = try await run(adb, ["-s", serial, "install", "-r", apk.path]).output
            } catch {
                state = .failed(file: name, reason: "เรียก adb ไม่ได้: \(error.localizedDescription)", code: nil)
                return
            }
            guard AdbInstallMessage.isSuccess(output) else {
                state = .failed(file: name, reason: AdbInstallMessage.reason(for: output), code: AdbInstallMessage.failureCode(in: output))
                return
            }
        }
        state = .done(file: apks.count == 1 ? apks[0].lastPathComponent : "\(apks.count) ไฟล์")
    }
}

/// Runs adb and collects what it prints, without blocking the main thread.
enum AdbRunner {
    @Sendable
    static func run(adb: URL, arguments: [String]) async throws -> (status: Int32, output: String) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                do {
                    let process = Process()
                    process.executableURL = adb
                    process.arguments = arguments
                    let pipe = Pipe()
                    process.standardOutput = pipe
                    process.standardError = pipe
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(returning: (process.terminationStatus, String(decoding: data, as: UTF8.self)))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
