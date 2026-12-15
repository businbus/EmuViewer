import Foundation
import os

/// An Android that is installed in the SDK and can be used to make an emulator.
struct InstalledAndroid: Identifiable, Hashable {
    let id: String // For example "android-37.0/google_apis_playstore/arm64-v8a".
    let api: Int
    let hasGooglePlay: Bool

    /// The parts of the id: the version folder, the kind of image (tag) and the CPU type.
    var versionFolder: String { part(0) }
    var tag: String { part(1) }
    var abi: String { part(2) }

    private func part(_ index: Int) -> String {
        let parts = id.split(separator: "/").map(String.init)
        return index < parts.count ? parts[index] : ""
    }

    var label: String {
        let name = AndroidRelease.name(api: api)
        return hasGooglePlay ? "\(name) มี Google Play" : name
    }

    static func findAll() -> [InstalledAndroid] {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Android/sdk/system-images")
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] // None installed yet.
        var found: [InstalledAndroid] = []
        for version in versions {
            found += tags(in: folder, version: version)
        }
        return found.sorted { $0.api > $1.api }
    }

    private static func tags(in folder: URL, version: String) -> [InstalledAndroid] {
        guard let api = apiLevel(of: version) else {
            return [] // Not a folder named android-NN, so it is not an Android version.
        }
        let versionFolder = folder.appending(path: version)
        let tags = (try? FileManager.default.contentsOfDirectory(atPath: versionFolder.path)) ?? []
        var images: [InstalledAndroid] = []
        for tag in tags where !tag.hasPrefix(".") {
            let abis = (try? FileManager.default.contentsOfDirectory(atPath: versionFolder.appending(path: tag).path)) ?? []
            images += abis.map { InstalledAndroid(id: "\(version)/\(tag)/\($0)", api: api, hasGooglePlay: tag.contains("playstore")) }
        }
        return images
    }

    private static func apiLevel(of version: String) -> Int? {
        guard version.hasPrefix("android-") else {
            return nil
        }
        let number = version.replacing("android-", with: "")
        return Int(number.split(separator: ".").first ?? "")
    }
}

/// A camera of this Mac that an emulator can use.
struct MacCamera: Hashable {
    let name: String
    let label: String // "webcam0", "webcam1", ...

    private static let logger = Logger(subsystem: "local.emuviewer", category: "cameras")
    private static let timeout: UInt64 = 10_000_000_000 // Nanoseconds.

    /// Asks the emulator for the cameras. Returns an empty list, and logs why, if it cannot.
    static func findAll() async -> [MacCamera] {
        let emulator = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Android/sdk/emulator/emulator")
        let process = Process()
        process.executableURL = emulator
        process.arguments = ["-webcam-list"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe() // The emulator prints a warning about Continuity Cameras here.
        do {
            try process.run()
        } catch {
            logger.error("Could not run the emulator to list cameras: \(error.localizedDescription)")
            return []
        }
        let watchdog = Task {
            try await Task.sleep(nanoseconds: timeout)
            process.terminate()
        }
        let data = await Task.detached { output.fileHandleForReading.readDataToEndOfFile() }.value
        watchdog.cancel()
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// Lines look like: Camera 'FaceTime HD Camera' can be specified by label as 'webcam0' or by id as '...'
    static func parse(_ text: String) -> [MacCamera] {
        var cameras: [MacCamera] = []
        for line in text.split(whereSeparator: \.isNewline) where line.contains("specified by label as") {
            let parts = line.split(separator: "'", omittingEmptySubsequences: false)
            guard parts.count >= 4 else {
                logger.error("Unexpected line from -webcam-list: \(line)")
                continue
            }
            cameras.append(MacCamera(name: String(parts[1]), label: String(parts[3])))
        }
        return cameras
    }
}

/// One entry of a camera picker.
struct CameraOption: Hashable, Identifiable {
    let value: String // What goes into hw.camera.front or hw.camera.back.
    let name: String

    var id: String { value }

    /// The choices for one camera. The value that is set now is always in the list, so the picker never shows nothing.
    static func options(cameras: [MacCamera], current: String, allowsVirtualScene: Bool) -> [CameraOption] {
        var options = [
            CameraOption(value: "none", name: "ไม่มีกล้อง"),
            CameraOption(value: "emulated", name: "ภาพจำลอง"),
        ]
        if allowsVirtualScene {
            options.append(CameraOption(value: "virtualscene", name: "Virtual scene"))
        }
        options += cameras.map { CameraOption(value: $0.label, name: $0.name) }
        if !options.contains(where: { $0.value == current }) {
            options.append(CameraOption(value: current, name: "ไม่พบกล้องที่เลือกไว้ (\(current))"))
        }
        return options
    }
}
