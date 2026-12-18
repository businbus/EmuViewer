import Foundation
import Observation

/// Collects the lines that the reader task gets from adb, until the main actor takes them.
/// The reader can be much faster than the window, so lines are handed over in batches.
actor LogcatLineBuffer {
    private var lines: [String] = []
    private var finished = false
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    var isFinished: Bool { finished }

    func append(_ line: String) {
        lines.append(line)
        if lines.count > limit {
            lines.removeFirst(lines.count - limit) // The window is paused or slow: the oldest lines go first.
        }
    }

    func finish() {
        finished = true
    }

    func drain() -> [String] {
        defer { lines = [] }
        return lines
    }
}

/// `adb -s SERIAL logcat -v threadtime`, running.
final class LogcatProcess: @unchecked Sendable {
    private let process = Process()
    private let pipe = Pipe()

    init(adb: URL, serial: String) {
        process.executableURL = adb
        process.arguments = ["-s", serial, "logcat", "-v", "threadtime"]
        process.standardOutput = pipe
        process.standardError = pipe // The reason adb gives for failing (device offline...) is shown as a line.
    }

    func start() throws {
        try process.run()
    }

    var lines: AsyncLineSequence<FileHandle.AsyncBytes> {
        pipe.fileHandleForReading.bytes.lines
    }

    func terminate() {
        guard process.isRunning else {
            return // Intentional no-op: adb already ended.
        }
        process.terminate()
    }
}

/// The logcat of one emulator: reads it, keeps the last lines, and keeps the list that passes the filter.
@MainActor
@Observable
final class LogcatSession {
    enum State: Equatable {
        case waitingForDevice
        case running
        case ended
        case failed(String)
    }

    static let maxEntries = 50_000
    /// Waiting uses `Task.sleep(nanoseconds:)` for the same reason as in EmulatorProcess.
    /// New lines are taken four times a second. More often redraws a long list for little gain and makes it stutter.
    private static let flushInterval: UInt64 = 250_000_000
    private static let pollInterval: UInt64 = 2_000_000_000

    private(set) var state: State = .waitingForDevice
    private(set) var visible: [LogcatLine] = []
    private(set) var totalCount = 0
    private(set) var filterProblem: String?
    private(set) var packages: [String] = []
    var isPaused = false

    var filter = LogcatFilter() {
        didSet { applyFilter() }
    }

    /// The app chosen in the filter bar. Its process ids are looked up again every two seconds, because an app that
    /// is restarted gets a new one. The old ones stay in the filter, so lines from before the restart stay visible.
    var selectedPackage: String? {
        didSet { packageChanged() }
    }

    @ObservationIgnored private var entries: [LogcatEntry] = []
    @ObservationIgnored private var parser = LogcatParser()
    @ObservationIgnored private var matcher = LogcatMatcher.everything
    @ObservationIgnored private var knownPids = Set<Int>()
    @ObservationIgnored private var serial: String?
    @ObservationIgnored private var process: LogcatProcess?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private let adb: URL
    @ObservationIgnored private let findSerial: @MainActor (String) -> String?

    /// - Parameter findSerial: The adb name of a running emulator, such as `emulator-5554`. Nil while it has none.
    init(
        adb: URL = AndroidSDK.current.folder.appending(path: "platform-tools/adb"),
        findSerial: @escaping @MainActor (String) -> String? = LogcatSession.runningSerial
    ) {
        self.adb = adb
        self.findSerial = findSerial
    }

    static func runningSerial(deviceID: String) -> String? {
        EmulatorProcess.runningEmulators().first { $0.deviceID == deviceID }?.adbSerial
    }

    // MARK: Start and stop

    /// Waits until the emulator has an adb name, then reads its logcat until `stop()`.
    func start(deviceID: String) {
        guard tasks.isEmpty else {
            return // Intentional no-op: already started.
        }
        tasks.append(Task { await self.run(deviceID: deviceID) })
        tasks.append(Task { await self.watchPackages() })
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        process?.terminate()
        process = nil
    }

    func clear() {
        entries = []
        visible = []
        totalCount = 0
    }

    private func run(deviceID: String) async {
        guard let serial = await waitForSerial(deviceID: deviceID) else {
            return // Cancelled while waiting.
        }
        self.serial = serial
        guard FileManager.default.isExecutableFile(atPath: adb.path) else {
            state = .failed("ไม่เจอ adb ติดตั้ง Platform-Tools ก่อน")
            return
        }
        let logcat = LogcatProcess(adb: adb, serial: serial)
        do {
            try logcat.start()
        } catch {
            state = .failed("เรียก adb ไม่ได้: \(error.localizedDescription)")
            return
        }
        process = logcat
        state = .running
        await loadPackages()
        await read(logcat)
    }

    private func waitForSerial(deviceID: String) async -> String? {
        while !Task.isCancelled {
            if let serial = findSerial(deviceID) {
                return serial
            }
            try? await Task.sleep(nanoseconds: Self.pollInterval) // Cancelling ends the loop through isCancelled.
        }
        return nil
    }

    /// Reads on another task and takes the lines in batches, so a flood of lines does not make the window stutter.
    private func read(_ logcat: LogcatProcess) async {
        let buffer = LogcatLineBuffer(limit: Self.maxEntries)
        let reader = Task.detached { [lines = logcat.lines] in
            do {
                for try await line in lines {
                    await buffer.append(line)
                }
            } catch {
                await buffer.append("adb: \(error.localizedDescription)")
            }
            await buffer.finish()
        }
        while !Task.isCancelled {
            let readerIsDone = await buffer.isFinished
            if !isPaused {
                ingest(await buffer.drain())
            }
            if readerIsDone && !isPaused {
                state = .ended
                return
            }
            try? await Task.sleep(nanoseconds: Self.flushInterval) // Cancelling ends the loop through isCancelled.
        }
        reader.cancel()
    }

    // MARK: Lines

    private func ingest(_ lines: [String]) {
        guard !lines.isEmpty else {
            return
        }
        var added: [LogcatEntry] = []
        for line in lines {
            if let entry = parser.parse(line) {
                added.append(entry)
            }
        }
        entries.append(contentsOf: added)
        totalCount = entries.count
        appendVisible(added.filter(matcher.matches))
        dropOldestIfTooMany()
    }

    private func dropOldestIfTooMany() {
        let overflow = entries.count - Self.maxEntries
        guard overflow > 0 else {
            return
        }
        entries.removeFirst(overflow)
        totalCount = entries.count
        let oldestKept = entries[0].id
        let staleCount = visible.prefix { $0.id < oldestKept }.count
        visible.removeFirst(staleCount)
        if let first = visible.first, first.repeatsTag {
            visible[0] = LogcatLine(entry: first.entry, repeatsTag: false) // Nothing is above it any more.
        }
    }

    /// Adds lines to the end of the list, working out once for each line whether its tag repeats the one above.
    private func appendVisible(_ entries: [LogcatEntry]) {
        var previousTag = visible.last?.entry.tag
        visible.reserveCapacity(visible.count + entries.count)
        for entry in entries {
            visible.append(LogcatLine(entry: entry, repeatsTag: entry.tag == previousTag))
            previousTag = entry.tag
        }
    }

    // MARK: Filter

    private func applyFilter() {
        do {
            matcher = try filter.makeMatcher()
            filterProblem = nil
        } catch {
            matcher = .everything // The old text would hide everything while the user is still typing the regex.
            filterProblem = error.localizedDescription
        }
        visible = []
        appendVisible(entries.filter(matcher.matches))
    }

    // MARK: Apps

    private func packageChanged() {
        knownPids = []
        guard selectedPackage != nil else {
            filter.pids = nil
            return
        }
        filter.pids = []
        Task { await refreshPids() }
    }

    func reloadPackages() {
        Task { await loadPackages() }
    }

    private func loadPackages() async {
        guard let serial, let output = try? await AdbRunner.run(adb: adb, arguments: ["-s", serial, "shell", "pm", "list", "packages", "-3"]).output else {
            return // Without the list the filter by app is simply empty. Logcat itself still works.
        }
        packages = output.split(whereSeparator: \.isNewline)
            .map { $0.replacing("package:", with: "").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .sorted()
    }

    private func watchPackages() async {
        while !Task.isCancelled {
            await refreshPids()
            try? await Task.sleep(nanoseconds: Self.pollInterval) // Cancelling ends the loop through isCancelled.
        }
    }

    private func refreshPids() async {
        guard let package = selectedPackage, let serial else {
            return // Nothing chosen, or the device has no adb name yet.
        }
        guard let output = try? await AdbRunner.run(adb: adb, arguments: ["-s", serial, "shell", "pidof", package]).output else {
            return // adb failed: keep the pids that are known.
        }
        guard package == selectedPackage else {
            return // The user chose another app while adb was answering.
        }
        let found = output.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        let merged = knownPids.union(found)
        guard merged != knownPids else {
            return
        }
        knownPids = merged
        filter.pids = merged
    }

    // MARK: Output

    func text(of entries: [LogcatEntry]) -> String {
        entries.map(\.plainText).joined(separator: "\n")
    }
}

extension LogcatMatcher {
    static let everything = LogcatMatcher(filter: LogcatFilter(), regex: nil)
}
