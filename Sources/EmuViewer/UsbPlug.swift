import Foundation
import Observation

/// One line of what the app and the pretend Arduino said to each other.
struct SerialMessage: Identifiable, Equatable {
    let id = UUID()
    let fromApp: Bool
    let text: String
}

/// One thing that the app printed.
struct PrintJob: Identifiable {
    enum Delivery: Equatable {
        case keptOnly
        case sending(String)
        /// The Mac took the job. This does not tell whether paper came out.
        case queued(String)
        case failed(String)
    }

    let id = UUID()
    let number: Int
    let date: Date
    let data: Data
    let blocks: [ReceiptBlock]
    var delivery: Delivery
}

/// Collects bytes from the app into lines.
struct LineCollector {
    private var pending = Data()

    var hasPending: Bool { !pending.isEmpty }

    mutating func add(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        while let end = pending.firstIndex(of: 0x0A) {
            lines.append(Self.text(pending[pending.startIndex..<end]))
            pending = Data(pending[pending.index(after: end)...])
        }
        return lines
    }

    /// What arrived without a line end.
    mutating func takePending() -> String? {
        guard hasPending else {
            return nil
        }
        defer { pending = Data() }
        return Self.text(pending)
    }

    private static func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self).replacing("\r", with: "")
    }
}

/// The pretend USB device of one emulator window.
@MainActor
@Observable
final class UsbPlug {
    enum State: Equatable {
        case unplugged
        case plugging
        case plugged
        case failed(String)
    }

    static let printerQueueKey = "receiptPrinterQueue"
    private static let keptMessages = 500
    private static let keptJobs = 50
    /// ESC/POS has no end-of-job mark, so a job ends when nothing has arrived for this long.
    private static let jobQuietTime: UInt64 = 1_000_000_000
    private static let lineQuietTime: UInt64 = 300_000_000

    var kind = UsbGadgetKind.arduino
    private(set) var state = State.unplugged
    private(set) var baud: Int?
    private(set) var messages: [SerialMessage] = []
    private(set) var jobs: [PrintJob] = []

    @ObservationIgnored private var program: Process?
    @ObservationIgnored private var toDevice: FileHandle?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var lines = LineCollector()
    @ObservationIgnored private var printing = Data()
    @ObservationIgnored private var quietTimer: Task<Void, Never>?
    @ObservationIgnored private var jobCount = 0

    private let files: URL

    init(files: URL = UsbGadgetSetup.bundledFiles) {
        self.files = files
    }

    var isBusy: Bool {
        state == .plugging || state == .plugged
    }

    /// - Parameter serial: The adb name of the emulator, such as `emulator-5554`. Nil while it is still starting.
    func plug(serial: String?) {
        guard !isBusy else {
            return // Intentional no-op: the button is not there in these states.
        }
        guard let serial else {
            state = .failed("เครื่องยังเปิดไม่เสร็จ รอให้เห็นหน้าจอก่อน")
            return
        }
        state = .plugging
        baud = nil
        let adb = AndroidSDK.current.folder.appending(path: "platform-tools/adb")
        let setup = UsbGadgetSetup(adb: adb, serial: serial, files: files)
        let kind = kind
        work = Task {
            do {
                try await setup.prepare(kind)
                try Task.checkCancellation()
                try start(setup, kind)
            } catch is CancellationError {
                return // Intentional no-op: unplugged while it was getting ready.
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func unplug() {
        work?.cancel()
        work = nil
        // End of input tells the program to leave, which unplugs the device.
        try? toDevice?.close() // Already closed if the program has gone.
        toDevice = nil
        program = nil
        finishPending()
        state = .unplugged
    }

    /// Sends a line from the pretend Arduino to the app.
    func send(_ text: String) {
        guard state == .plugged, let toDevice, !text.isEmpty else {
            return // Intentional no-op: the field is disabled when there is nobody to send to.
        }
        do {
            try toDevice.write(contentsOf: Data((text + "\n").utf8))
            append(SerialMessage(fromApp: false, text: text))
        } catch {
            state = .failed("ส่งข้อความไม่ได้: \(error.localizedDescription)")
        }
    }

    func clearMessages() {
        messages = []
    }

    func clearJobs() {
        jobs = []
    }

    func printAgain(_ id: PrintJob.ID, on queue: String) {
        guard let job = jobs.first(where: { $0.id == id }) else {
            return // Intentional no-op: the list was cleared.
        }
        deliver(job.id, job.data, to: queue)
    }

    private func start(_ setup: UsbGadgetSetup, _ kind: UsbGadgetKind) throws {
        let process = Process()
        process.executableURL = setup.adb
        process.arguments = setup.programArguments(kind)
        let input = Pipe()
        let output = Pipe()
        let notes = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = notes
        read(output) { [weak self] data in self?.receive(data, kind) }
        read(notes) { [weak self] data in self?.note(data) }
        process.terminationHandler = { [weak self] ended in
            Task { @MainActor in self?.programEnded(ended) }
        }
        try process.run()
        program = process
        toDevice = input.fileHandleForWriting
        state = .plugged
    }

    private func read(_ pipe: Pipe, _ handle: @escaping @MainActor @Sendable (Data) -> Void) {
        pipe.fileHandleForReading.readabilityHandler = { file in
            let data = file.availableData
            guard !data.isEmpty else {
                file.readabilityHandler = nil // The program has ended.
                return
            }
            // The main queue keeps the pieces in the order they arrived.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { handle(data) }
            }
        }
    }

    private func programEnded(_ ended: Process) {
        guard ended === program else {
            return // Intentional no-op: it was unplugged here.
        }
        program = nil
        toDevice = nil
        finishPending()
        state = .failed("อุปกรณ์จำลองหลุด เครื่องอาจปิดหรือรีบูตไปแล้ว เสียบใหม่ได้")
    }

    /// The program reports on stderr, for example the baud rate that the app chose.
    private func note(_ data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        guard let match = text.firstMatch(of: /the app set (\d+) baud/) else {
            return // Intentional no-op: the other notes are not shown.
        }
        baud = Int(match.1)
    }

    private func receive(_ data: Data, _ kind: UsbGadgetKind) {
        quietTimer?.cancel()
        switch kind {
        case .arduino:
            for line in lines.add(data) {
                append(SerialMessage(fromApp: true, text: line))
            }
        case .printer:
            printing.append(data)
        }
        guard lines.hasPending || !printing.isEmpty else {
            return
        }
        let quietTime = kind == .printer ? Self.jobQuietTime : Self.lineQuietTime
        quietTimer = Task {
            do {
                try await Task.sleep(nanoseconds: quietTime)
            } catch {
                return // More data arrived, so the timer starts again.
            }
            finishPending()
        }
    }

    private func finishPending() {
        quietTimer?.cancel()
        if let line = lines.takePending() {
            append(SerialMessage(fromApp: true, text: line))
        }
        if !printing.isEmpty {
            finishJob(printing)
            printing = Data()
        }
    }

    private func finishJob(_ data: Data) {
        jobCount += 1
        let job = PrintJob(
            number: jobCount, date: Date(), data: data, blocks: ReceiptDecoder.blocks(in: data), delivery: .keptOnly)
        jobs.insert(job, at: 0)
        jobs = Array(jobs.prefix(Self.keptJobs))
        let queue = UserDefaults.standard.string(forKey: Self.printerQueueKey) ?? ""
        guard !queue.isEmpty else {
            return // Intentional no-op: the user chose to only keep the jobs.
        }
        deliver(job.id, data, to: queue)
    }

    private func deliver(_ id: PrintJob.ID, _ data: Data, to queue: String) {
        mark(id, .sending(queue))
        Task {
            do {
                try await MacPrinters.send(data, to: queue)
                mark(id, .queued(queue))
            } catch {
                mark(id, .failed(error.localizedDescription))
            }
        }
    }

    private func mark(_ id: PrintJob.ID, _ delivery: PrintJob.Delivery) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else {
            return // Intentional no-op: the list was cleared.
        }
        jobs[index].delivery = delivery
    }

    private func append(_ message: SerialMessage) {
        messages.append(message)
        if messages.count > Self.keptMessages {
            messages.removeFirst(messages.count - Self.keptMessages)
        }
    }
}
