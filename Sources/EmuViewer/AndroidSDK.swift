import Foundation

/// One of the three tools that the app needs from the Android SDK.
enum SDKTool: CaseIterable, Identifiable {
    case emulator
    case platformTools
    case commandLineTools

    var id: String { packagePath }

    var title: String {
        switch self {
        case .emulator: "Android Emulator"
        case .platformTools: "adb (Platform-Tools)"
        case .commandLineTools: "Command-line Tools"
        }
    }

    /// The name that sdkmanager and Google's package list use.
    var packagePath: String {
        switch self {
        case .emulator: "emulator"
        case .platformTools: "platform-tools"
        case .commandLineTools: "cmdline-tools;latest"
        }
    }

    /// A file that is there once the tool is installed.
    var file: String {
        switch self {
        case .emulator: "emulator/emulator"
        case .platformTools: "platform-tools/adb"
        case .commandLineTools: "cmdline-tools/latest/bin/sdkmanager"
        }
    }
}

/// The Android SDK folder that the app uses.
struct AndroidSDK {
    static let savedFolderKey = "sdkFolder"

    let folder: URL

    /// The folder the user chose, else ANDROID_HOME or ANDROID_SDK_ROOT, else the one Android Studio makes.
    static var current: AndroidSDK {
        let saved = UserDefaults.standard.string(forKey: savedFolderKey)
        return AndroidSDK(folder: locateFolder(saved: saved, environment: ProcessInfo.processInfo.environment))
    }

    static func locateFolder(
        saved: String?, environment: [String: String],
        home: URL = FileManager.default.homeDirectoryForCurrentUser, fileManager: FileManager = .default
    ) -> URL {
        if let saved, !saved.isEmpty {
            return URL(filePath: saved)
        }
        for name in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
            if let path = environment[name], fileManager.fileExists(atPath: path) {
                return URL(filePath: path)
            }
        }
        return home.appending(path: "Library/Android/sdk")
    }

    static func remember(_ folder: URL) {
        UserDefaults.standard.set(folder.path, forKey: savedFolderKey)
    }

    func url(of tool: SDKTool) -> URL {
        folder.appending(path: tool.file)
    }

    func has(_ tool: SDKTool) -> Bool {
        FileManager.default.isExecutableFile(atPath: url(of: tool).path)
    }

    var missingTools: [SDKTool] {
        SDKTool.allCases.filter { !has($0) }
    }

    var systemImagesFolder: URL {
        folder.appending(path: "system-images")
    }
}

/// Finds a Java for sdkmanager. A Mac app does not get the JAVA_HOME of the user's terminal.
enum JavaLocator {
    static func javaHome(
        environment: [String: String] = ProcessInfo.processInfo.environment, fileManager: FileManager = .default
    ) -> URL? {
        var candidates: [String] = []
        if let configured = environment["JAVA_HOME"] {
            candidates.append(configured)
        }
        candidates += androidStudioJavaFolders(fileManager)
        if let installed = systemJavaHome() {
            candidates.append(installed)
        }
        return candidates.map { URL(filePath: $0) }.first { fileManager.isExecutableFile(atPath: $0.appending(path: "bin/java").path) }
    }

    /// Android Studio brings its own Java, in any of its app names ("Android Studio", "Android Studio Preview"...).
    private static func androidStudioJavaFolders(_ fileManager: FileManager) -> [String] {
        let applications = ["/Applications", NSHomeDirectory() + "/Applications"]
        var found: [String] = []
        for folder in applications {
            let names = (try? fileManager.contentsOfDirectory(atPath: folder)) ?? [] // No such folder: nothing there.
            for name in names.sorted() where name.hasPrefix("Android Studio") && name.hasSuffix(".app") {
                found.append("\(folder)/\(name)/Contents/jbr/Contents/Home")
            }
        }
        return found
    }

    private static func systemJavaHome() -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/libexec/java_home")
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil // The tool is not there.
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return nil // No Java is installed.
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
