import Foundation

/// The pretend USB devices that can be plugged into an emulator. With both, Android sees one device that does both.
enum UsbGadgetKind: String, CaseIterable, Identifiable, Sendable {
    case arduino
    case printer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .arduino: "Arduino"
        case .printer: "เครื่องพิมพ์"
        }
    }

    var deviceName: String {
        switch self {
        case .arduino: "Arduino Uno"
        case .printer: "POS-80 (ESC/POS)"
        }
    }

    var demoAppName: String {
        switch self {
        case .arduino: "Serial Test"
        case .printer: "Print Test"
        }
    }

    var demoAppPackage: String {
        switch self {
        case .arduino: "local.emuviewer.serialtest"
        case .printer: "local.emuviewer.printtest"
        }
    }

    var demoAppFile: String {
        switch self {
        case .arduino: "serial-test.apk"
        case .printer: "print-test.apk"
        }
    }

    /// The program that pretends to be the device, inside the emulator.
    var program: String {
        "fake_\(rawValue)"
    }
}

/// Gets an emulator ready for a pretend USB device. Everything is forgotten when the emulator restarts.
struct UsbGadgetSetup: Sendable {
    private static let guestFolder = "/data/local/tmp/"
    private static let shortTimeout: TimeInterval = 30
    private static let setupTimeout: TimeInterval = 90
    private static let bootAttempts = 90
    private static let setupScript = "usb-setup.sh"

    let adb: URL
    let serial: String
    /// The folder in the app that holds the programs and scripts. build-swift.sh fills it.
    let files: URL

    static var bundledFiles: URL {
        (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "usb")
    }

    /// - Parameter kinds: Everything that should be plugged in from now on. No program may still be running.
    func prepare(_ kinds: [UsbGadgetKind]) async throws {
        let programs = kinds.map { files.appending(path: $0.program) }
        for program in programs where !FileManager.default.fileExists(atPath: program.path) {
            throw AppError("แอปนี้ไม่มีโปรแกรม \(program.lastPathComponent) มาด้วย build ใหม่ด้วย build-swift.sh บนเครื่องที่มี NDK")
        }
        try await becomeRoot()
        let script = files.appending(path: Self.setupScript)
        let sources = programs.map(\.path) + [script.path]
        try await check(["push"] + sources + [Self.guestFolder], failure: "ส่งโปรแกรมเข้าเครื่องไม่ได้")
        try await check(
            ["shell", "sh", Self.guestFolder + Self.setupScript] + kinds.map(\.rawValue),
            failure: "เตรียม USB ในเครื่องไม่ได้", timeout: Self.setupTimeout)
        try await waitForAndroid()
        for kind in kinds {
            try await installDemoApp(kind)
        }
    }

    /// The arguments for the program that stays running for as long as the device is plugged in.
    func programArguments(_ kind: UsbGadgetKind) -> [String] {
        ["-s", serial, "shell", "-T", Self.guestFolder + kind.program]
    }

    /// Puts the demo app in the emulator if it is not there yet, so there is something to try the device with.
    private func installDemoApp(_ kind: UsbGadgetKind) async throws {
        let installed = try await adbRun(["shell", "pm", "list", "packages", kind.demoAppPackage]).output
        guard !installed.contains("package:\(kind.demoAppPackage)") else {
            return // Intentional no-op: already there.
        }
        try await check(
            ["install", files.appending(path: kind.demoAppFile).path],
            failure: "ลง \(kind.demoAppName) ไม่ได้", timeout: Self.setupTimeout)
    }

    private func becomeRoot() async throws {
        _ = try await adbRun(["root"])
        try await check(["wait-for-device"], failure: "เครื่องไม่ตอบหลังจากเปิด adb แบบ root")
        let user = try await adbRun(["shell", "id", "-u"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard user == "0" else {
            throw AppError("เครื่องนี้ใช้อุปกรณ์จำลองไม่ได้ เพราะ image แบบ Google Play ไม่ให้สิทธิ์ root")
        }
    }

    /// The setup script restarts Android's services the first time, so this waits until they are back.
    private func waitForAndroid() async throws {
        for _ in 0..<Self.bootAttempts {
            try Task.checkCancellation()
            let booted = try await adbRun(["shell", "getprop", "sys.boot_completed"]).output
            if booted.trimmingCharacters(in: .whitespacesAndNewlines) == "1" {
                return
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        throw AppError("Android ยังไม่กลับมาหลังจากรีสตาร์ทบริการ")
    }

    private func check(_ arguments: [String], failure: String, timeout: TimeInterval = shortTimeout) async throws {
        let result = try await adbRun(arguments, timeout: timeout)
        guard result.status == 0 else {
            throw AppError("\(failure): \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    private func adbRun(_ arguments: [String], timeout: TimeInterval = shortTimeout) async throws -> CommandResult {
        try await CommandRunner.run(adb, ["-s", serial] + arguments, timeout: timeout)
    }
}
