import CryptoKit
import Foundation
import os

/// Installs Android system images and the SDK tools. System images are downloaded and unpacked here, without Java.
/// The other tools go through sdkmanager, which has to be downloaded from Google first. The windows and the menu only read what it says.
@MainActor
@Observable
final class AndroidInstaller {
    enum Stage {
        case preparing
        case downloading
        case unpacking
    }

    enum Phase: Equatable {
        case idle
        case working
        /// sdkmanager shows its license and waits. Only the user may accept it.
        case askingLicense(String)
        case done
        case failed(String)
    }

    struct Job: Equatable {
        let title: String // For example "Android 15".
        let packages: [String] // As sdkmanager names them.
        let totalBytes: Int // What Google says will be downloaded, 0 if not known.
        let imageID: String? // Set when a system image is installed, so the form can choose it.
    }

    private static let logger = Logger(subsystem: "local.emuviewer", category: "installer")
    private static let commandLineToolsPackage = "cmdline-tools;latest"
    private static let freeSpaceFactor = 2.5 // The download, and the same again unpacked, with some room.

    private(set) var phase = Phase.idle
    private(set) var job: Job?
    private(set) var percent: Int?
    private(set) var stage = Stage.preparing
    /// Goes up each time an install finishes, so that other windows know to look at the installed Androids again.
    private(set) var completedCount = 0
    private(set) var lastInstalledImageID: String?
    var hasAskedForSetup = false

    @ObservationIgnored private let makeSDK: () -> AndroidSDK
    @ObservationIgnored private let findJava: () -> URL?
    /// System images are downloaded and unpacked here, so Java is not needed. sdkmanager is still used for the other packages.
    @ObservationIgnored private let installsImagesDirectly: Bool
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var licenseAnswer: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var catalog: RepositoryCatalog?
    @ObservationIgnored private var recentLines: [String] = []

    init(
        makeSDK: @escaping () -> AndroidSDK = { .current }, findJava: @escaping () -> URL? = { JavaLocator.javaHome() },
        installsImagesDirectly: Bool = true
    ) {
        self.makeSDK = makeSDK
        self.findJava = findJava
        self.installsImagesDirectly = installsImagesDirectly
    }

    var isBusy: Bool {
        switch phase {
        case .working, .askingLicense:
            return true
        case .idle, .done, .failed:
            return false
        }
    }

    // MARK: Starting

    func install(_ choice: AndroidChoice) {
        start(Job(title: choice.name, packages: [choice.packagePath], totalBytes: choice.sizeBytes, imageID: choice.imageID))
    }

    func installMissingTools(_ tools: [SDKTool], catalog: RepositoryCatalog?) {
        // sdkmanager comes first, because it installs the others.
        let ordered = tools.sorted { $0 == .commandLineTools && $1 != .commandLineTools }
        let bytes = ordered.compactMap { catalog?.size(of: $0) }.reduce(0, +)
        start(Job(title: "เครื่องมือของ Android SDK", packages: ordered.map(\.packagePath), totalBytes: bytes, imageID: nil))
    }

    func retry() {
        guard let job, case .failed = phase else {
            return // Intentional no-op: only a failed install can be tried again.
        }
        start(job)
    }

    private func start(_ job: Job) {
        guard !isBusy else {
            return // Intentional no-op: one install at a time.
        }
        self.job = job
        phase = .working
        percent = nil
        stage = .preparing
        recentLines = []
        task = Task { await run(job) }
    }

    // MARK: Asking and stopping

    /// The user's answer to the license. Nothing is installed unless it is yes.
    func answerLicense(accepted: Bool) {
        guard case .askingLicense = phase else {
            return // Intentional no-op: nothing is asking.
        }
        phase = .working
        licenseAnswer?.resume(returning: accepted)
        licenseAnswer = nil
    }

    func cancel() {
        task?.cancel()
        licenseAnswer?.resume(returning: false)
        licenseAnswer = nil
    }

    /// For quitting the app: returns after the install has stopped and its partial files are gone.
    func cancelAndWait() async {
        cancel()
        await task?.value
    }

    /// Closes the result ("done" or "failed") so the next install starts clean.
    func finish() {
        guard !isBusy else {
            return // Intentional no-op: an install is still going on.
        }
        phase = .idle
        job = nil
    }

    // MARK: Running

    private func run(_ job: Job) async {
        let sdk = makeSDK()
        let alreadyThere = Set(job.packages.filter { FileManager.default.fileExists(atPath: Self.folder(of: $0, in: sdk).path) })
        do {
            try await perform(job, in: sdk)
            lastInstalledImageID = job.imageID
            completedCount += 1
            phase = .done
        } catch is CancellationError {
            cleanUp(job, in: sdk, keeping: alreadyThere)
            phase = .idle
            self.job = nil
        } catch {
            Self.logger.error("Install failed: \(String(describing: error))")
            cleanUp(job, in: sdk, keeping: alreadyThere)
            phase = .failed(message(for: error))
        }
    }

    private func perform(_ job: Job, in sdk: AndroidSDK) async throws {
        try FileManager.default.createDirectory(at: sdk.folder, withIntermediateDirectories: true)
        try checkFreeSpace(for: job, in: sdk)
        if job.packages.contains(Self.commandLineToolsPackage), !sdk.has(.commandLineTools) {
            try await installCommandLineTools(into: sdk)
        }
        var others = job.packages.filter { $0 != Self.commandLineToolsPackage }
        if installsImagesDirectly {
            for image in others.filter({ $0.hasPrefix("system-images;") }) {
                try await installSystemImage(image, into: sdk)
            }
            others = others.filter { !$0.hasPrefix("system-images;") }
        }
        guard !others.isEmpty else {
            return
        }
        try await runSDKManager(sdk, installing: others)
    }

    private func checkFreeSpace(for job: Job, in sdk: AndroidSDK) throws {
        guard job.totalBytes > 0 else {
            return // Intentional no-op: the size is not known, so there is nothing to compare with.
        }
        let values = try sdk.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values.volumeAvailableCapacityForImportantUsage else {
            return // Intentional no-op: this volume does not tell its free space.
        }
        let needed = Int(Double(job.totalBytes) * Self.freeSpaceFactor)
        guard Int(free) >= needed else {
            throw AppError("พื้นที่ว่างไม่พอ ต้องใช้ราว \(needed.megabytesText) แต่เหลือ \(Int(free).megabytesText)")
        }
    }

    // MARK: sdkmanager

    private func runSDKManager(_ sdk: AndroidSDK, installing packages: [String]) async throws {
        try Task.checkCancellation() // Cancelling before the process runs would have nothing to stop.
        guard sdk.has(.commandLineTools) else {
            throw AppError("ยังไม่มี Command-line Tools ในโฟลเดอร์ SDK นี้")
        }
        guard let java = findJava() else {
            throw AppError("sdkmanager ต้องใช้ Java ติดตั้ง Android Studio หรือ JDK 17 ขึ้นไป แล้วลองใหม่")
        }
        let process = SDKManagerProcess(
            executable: sdk.url(of: .commandLineTools),
            arguments: ["--sdk_root=\(sdk.folder.path)"] + packages,
            environment: ["JAVA_HOME": java.path])
        var exitCode: Int32 = 0
        await withTaskCancellationHandler {
            for await event in process.start() {
                switch event {
                case .output(let text):
                    note(text)
                case .question(let text):
                    await answer(question: text, using: process)
                case .exited(let code):
                    exitCode = code
                }
            }
        } onCancel: {
            process.terminate()
        }
        try Task.checkCancellation()
        guard exitCode == 0 else {
            throw SDKManagerFailure(lines: recentLines)
        }
    }

    // MARK: System images, without sdkmanager

    /// Downloads the image from Google, checks it against the checksum in Google's list, unpacks it where
    /// sdkmanager would have put it, and writes the `package.xml` that sdkmanager would have written.
    private func installSystemImage(_ path: String, into sdk: AndroidSDK) async throws {
        let package = try await loadedPackage(path)
        try Task.checkCancellation()
        if !package.isLicenseAccepted(in: sdk) {
            guard await askLicense(package.licenseText) else {
                cancel() // Not accepting means not installing, and it is not a failure.
                throw CancellationError()
            }
            try package.recordLicenseAccepted(in: sdk)
        }
        let work = sdk.folder.appending(path: ".emuviewer-download")
        try? FileManager.default.removeItem(at: work) // A leftover of an earlier try.
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        stage = .downloading
        let zip = work.appending(path: package.zipURL.lastPathComponent)
        try await download(package.zipURL, to: zip)

        stage = .unpacking
        percent = nil
        try await Task.detached { try Self.verify(zip, sha1: package.sha1) }.value
        let unpacked = work.appending(path: "unpacked")
        try await Task.detached { try Self.unzip(zip, into: unpacked) }.value
        try Self.placeImage(from: unpacked, package: package, into: sdk)
    }

    private func loadedPackage(_ path: String) async throws -> SystemImagePackage {
        guard let address = SystemImagePackage.listAddress(for: path), let url = URL(string: address) else {
            throw AppError("ไม่รู้จักชนิดของ image \(path)")
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let text = String(data: data, encoding: .utf8) else {
            throw AppError("อ่านรายการจาก Google ไม่ได้")
        }
        guard let package = SystemImagePackage.parse(path: path, listText: text, listAddress: address) else {
            throw AppError("ไม่เจอ \(path) ในรายการของ Google")
        }
        return package
    }

    /// The zip holds one folder, named after the CPU type. It goes to its place in the SDK, with its package.xml.
    nonisolated static func placeImage(from unpacked: URL, package: SystemImagePackage, into sdk: AndroidSDK) throws {
        let folders = try FileManager.default.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        guard folders.count == 1, let image = folders.first else {
            throw AppError("ไฟล์ที่ดาวน์โหลดมาไม่มีโฟลเดอร์ image เพียงหนึ่งโฟลเดอร์")
        }
        let destination = sdk.folder.appending(path: package.relativeFolder)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination) // Only a broken half install can be here.
        try FileManager.default.moveItem(at: image, to: destination)
        try package.packageXML.write(to: destination.appending(path: "package.xml"), atomically: true, encoding: .utf8)
    }

    /// The window shows the license. Only the user may accept it.
    private func askLicense(_ text: String) async -> Bool {
        await withCheckedContinuation { continuation in
            licenseAnswer = continuation
            phase = .askingLicense(text)
        }
    }

    /// "Review licenses?" only shows the text. "Accept?" is the user's decision, so the window asks.
    private func answer(question: String, using process: SDKManagerProcess) async {
        guard question.contains("Accept?") else {
            process.answer("y\n")
            return
        }
        let accepted = await askLicense(Self.licenseText(from: question))
        process.answer(accepted ? "y\n" : "n\n")
        if !accepted {
            cancel() // Not accepting means not installing, and it is not a failure.
        }
    }

    /// The text between the license's name and its question.
    nonisolated static func licenseText(from question: String) -> String {
        let lines = question.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let body = lines.filter { !$0.hasPrefix("Accept?") && !$0.hasPrefix("Warning:") && !$0.hasPrefix("Review licenses") }
        return body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Progress lines look like "[=====   ] 45% Downloading ...". Everything else is kept for an error message.
    private func note(_ text: String) {
        guard let match = text.firstMatch(of: /(\d+)% (.*)/) else {
            let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty {
                recentLines = Array((recentLines + [line]).suffix(8))
            }
            return
        }
        percent = Int(match.1)
        let activity = String(match.2)
        if activity.contains("Download") {
            stage = .downloading
        } else if activity.contains("Unzipping") || activity.contains("Installing") {
            stage = .unpacking
        } else {
            stage = .preparing
        }
    }

    // MARK: Command-line tools

    /// sdkmanager is a download of its own. It is checked against the checksum in Google's list before it is used.
    private func installCommandLineTools(into sdk: AndroidSDK) async throws {
        let catalog = try await loadedCatalog()
        guard let package = catalog.package(path: Self.commandLineToolsPackage), let archive = catalog.archive(of: package),
              let url = URL(string: RepositoryCatalog.baseURL + archive.fileName) else {
            throw AppError("ไม่เจอ Command-line Tools สำหรับ Mac เครื่องนี้ในรายการของ Google")
        }
        let work = sdk.folder.appending(path: ".emuviewer-download")
        try? FileManager.default.removeItem(at: work) // A leftover of an earlier try.
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        stage = .downloading
        let zip = work.appending(path: archive.fileName)
        try await download(url, to: zip)

        stage = .unpacking
        percent = nil
        try await Task.detached { try Self.verify(zip, sha1: archive.sha1) }.value
        let unpacked = work.appending(path: "unpacked")
        try await Task.detached { try Self.unzip(zip, into: unpacked) }.value
        try Self.moveCommandLineTools(from: unpacked, into: sdk)
    }

    private func loadedCatalog() async throws -> RepositoryCatalog {
        if let catalog {
            return catalog
        }
        let loaded = try await RepositoryCatalog.load()
        catalog = loaded
        return loaded
    }

    private func download(_ url: URL, to destination: URL) async throws {
        let reporter = DownloadReporter(destination: destination) { [weak self] fraction in
            Task { @MainActor in self?.percent = Int(fraction * 100) }
        }
        let (temporaryFile, response) = try await URLSession.shared.download(from: url, delegate: reporter)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw AppError("ดาวน์โหลดจาก Google ไม่ได้ (รหัส \((response as? HTTPURLResponse)?.statusCode ?? 0))")
        }
        if !FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.moveItem(at: temporaryFile, to: destination) // The delegate did not get to move it.
        }
    }

    nonisolated static func verify(_ file: URL, sha1 expected: String) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = Insecure.SHA1()
        while let chunk = try handle.read(upToCount: 4_194_304), !chunk.isEmpty {
            hash.update(data: chunk)
        }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == expected.lowercased() else {
            throw AppError("ไฟล์ที่ดาวน์โหลดไม่ตรงกับ checksum ของ Google จึงไม่ใช้ ลองใหม่อีกครั้ง")
        }
    }

    nonisolated static func unzip(_ zip: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/unzip")
        process.arguments = ["-q", zip.path, "-d", folder.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw AppError("แตกไฟล์ที่ดาวน์โหลดมาไม่ได้ (unzip รหัส \(process.terminationStatus))")
        }
    }

    /// The zip holds a folder named cmdline-tools. sdkmanager expects it at cmdline-tools/latest.
    nonisolated static func moveCommandLineTools(from unpacked: URL, into sdk: AndroidSDK) throws {
        let inner = unpacked.appending(path: "cmdline-tools")
        guard FileManager.default.fileExists(atPath: inner.path) else {
            throw AppError("ไฟล์ที่ดาวน์โหลดมาไม่มีโฟลเดอร์ cmdline-tools")
        }
        let destination = sdk.folder.appending(path: "cmdline-tools/latest")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination) // Only a broken half install can be here.
        try FileManager.default.moveItem(at: inner, to: destination)
    }

    // MARK: After a failure

    private static func folder(of package: String, in sdk: AndroidSDK) -> URL {
        sdk.folder.appending(path: package.replacing(";", with: "/"))
    }

    /// Removes what this install created and did not finish, so that a cancelled install leaves nothing behind.
    private func cleanUp(_ job: Job, in sdk: AndroidSDK, keeping alreadyThere: Set<String>) {
        for package in job.packages where !alreadyThere.contains(package) {
            let folder = Self.folder(of: package, in: sdk)
            try? FileManager.default.removeItem(at: folder) // Nothing there is also fine.
            removeEmptyParents(of: folder, below: sdk.folder)
        }
        let temporary = sdk.folder.appending(path: ".temp")
        for leftover in (try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: leftover)
        }
        try? FileManager.default.removeItem(at: sdk.folder.appending(path: ".emuviewer-download"))
        removeSDKManagerCache(in: sdk)
    }

    /// sdkmanager keeps what it was unpacking in a hidden `.sdk` folder (about the size of the package) and
    /// removes it itself only when the install finished. Only a folder that looks like that cache is removed.
    private func removeSDKManagerCache(in sdk: AndroidSDK) {
        let cache = sdk.folder.appending(path: ".sdk")
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? [])
        guard names.isSubset(of: ["arch", "objects", "refs", "unzips"]), !names.isEmpty else {
            return // Intentional no-op: no cache, or a folder this app did not recognise.
        }
        try? FileManager.default.removeItem(at: cache)
    }

    private func removeEmptyParents(of folder: URL, below root: URL) {
        var parent = folder.deletingLastPathComponent()
        while parent.path.count > root.path.count {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? ["?"] // Unreadable: leave it.
            guard contents.isEmpty else {
                return
            }
            try? FileManager.default.removeItem(at: parent)
            parent = parent.deletingLastPathComponent()
        }
    }

    // MARK: Messages

    private func message(for error: Error) -> String {
        if let failure = error as? SDKManagerFailure {
            return failure.userMessage
        }
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "การเชื่อมต่อหลุด เช็กอินเทอร์เน็ตแล้วลองใหม่"
            default:
                return network.localizedDescription
            }
        }
        return error.localizedDescription
    }
}

/// sdkmanager ended with an error. Its last lines say why.
struct SDKManagerFailure: Error {
    let lines: [String]

    var userMessage: String {
        let text = lines.joined(separator: " ")
        if ["UnknownHost", "Connection", "connect", "timed out", "Timeout", "unreachable"].contains(where: text.contains) {
            return "การเชื่อมต่อหลุด เช็กอินเทอร์เน็ตแล้วลองใหม่"
        }
        guard let last = lines.last else {
            return "sdkmanager ล้มเหลวโดยไม่บอกสาเหตุ"
        }
        return "sdkmanager ล้มเหลว: \(last)"
    }
}

/// Tells how far a download is, and puts the finished file where it belongs before the system deletes it.
private final class DownloadReporter: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Double) -> Void

    init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else {
            return // Intentional no-op: the size is not known yet.
        }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        try? FileManager.default.moveItem(at: location, to: destination) // A failure is noticed by the caller.
    }
}
