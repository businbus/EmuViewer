import AppKit

/// For looking at the real windows without a screen grab: `-snapshotDir DIR` writes the window numbers of every window and
/// sheet a few seconds after launch, and `-openSheet form|install|setup` opens that sheet first.
/// Not part of the app's features.
@MainActor
enum SnapshotTool {
    static func startIfRequested(navigator: Navigator) {
        let defaults = UserDefaults.standard
        guard let directory = defaults.string(forKey: "snapshotDir") else {
            return // Intentional no-op: not asked for.
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            switch defaults.string(forKey: "openSheet") {
            case "form": navigator.sheet = .form(DeviceFormRequest(deviceID: nil))
            case "edit": navigator.sheet = .form(DeviceFormRequest(deviceID: defaults.string(forKey: "editDevice")))
            case "install": navigator.sheet = .install
            case "setup": navigator.sheet = .setup
            default: break
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            write(to: URL(filePath: directory))
        }
    }

    /// Writes the window numbers, so a screenshot tool can capture each window and sheet by its number.
    private static func write(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var lines: [String] = []
        for window in NSApp.windows where window.isVisible {
            for target in [window] + window.sheets {
                lines.append("\(target.windowNumber) \(target.title.isEmpty ? "sheet" : target.title) \(Int(target.frame.width))x\(Int(target.frame.height))")
            }
        }
        try? lines.joined(separator: "\n").write(to: directory.appending(path: "windows.txt"), atomically: true, encoding: .utf8)
    }
}
