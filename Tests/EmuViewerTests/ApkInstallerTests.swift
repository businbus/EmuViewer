import Foundation
import Testing

@testable import EmuViewer

@Suite struct AdbInstallMessageTests {
    @Test func readsTheFailureCode() {
        let output = "Performing Streamed Install\nadb: failed to install a.apk: Failure [INSTALL_FAILED_VERSION_DOWNGRADE: Downgrade detected]"
        #expect(AdbInstallMessage.failureCode(in: output) == "INSTALL_FAILED_VERSION_DOWNGRADE")
        #expect(!AdbInstallMessage.isSuccess(output))
    }

    @Test func knowsASuccess() {
        #expect(AdbInstallMessage.isSuccess("Performing Streamed Install\nSuccess\n"))
        #expect(AdbInstallMessage.failureCode(in: "Success") == nil)
    }

    @Test(arguments: [
        ("INSTALL_FAILED_VERSION_DOWNGRADE", "ใหม่กว่า"),
        ("INSTALL_FAILED_UPDATE_INCOMPATIBLE", "ลายเซ็น"),
        ("INSTALL_FAILED_NO_MATCHING_ABIS", "arm64"),
        ("INSTALL_FAILED_OLDER_SDK", "Android ใหม่กว่า"),
        ("INSTALL_FAILED_INSUFFICIENT_STORAGE", "พื้นที่"),
    ])
    func explainsKnownCodes(code: String, word: String) {
        #expect(AdbInstallMessage.reason(forCode: code).contains(word))
    }

    @Test func anUnknownFailureStillSaysTheOldAppIsSafe() {
        #expect(AdbInstallMessage.reason(for: "something odd").contains("แอปเดิมและข้อมูลยังอยู่"))
    }
}

@MainActor
@Suite struct ApkInstallerTests {
    private let adbFile = URL(filePath: "/bin/echo") // Any file that exists and can run.

    private func installer(outputs: [String], calls: Calls = Calls()) -> ApkInstaller {
        let box = Box(outputs: outputs)
        return ApkInstaller(adb: adbFile) { _, arguments in
            calls.add(arguments)
            return (0, box.next())
        }
    }

    final class Calls: @unchecked Sendable {
        private(set) var all: [[String]] = []
        func add(_ arguments: [String]) { all.append(arguments) }
    }

    final class Box: @unchecked Sendable {
        private var outputs: [String]
        init(outputs: [String]) { self.outputs = outputs }
        func next() -> String { outputs.isEmpty ? "" : outputs.removeFirst() }
    }

    @Test func installsOnTheDeviceItWasDroppedOn() async {
        let calls = Calls()
        let installer = installer(outputs: ["Success"], calls: calls)
        await installer.install([URL(filePath: "/tmp/app-release.apk")], serial: "emulator-5556")
        #expect(installer.state == .done(file: "app-release.apk"))
        #expect(calls.all == [["-s", "emulator-5556", "install", "-r", "/tmp/app-release.apk"]])
    }

    @Test func installsSeveralFilesInOrderAndStopsAtTheFirstFailure() async {
        let calls = Calls()
        let installer = installer(outputs: ["Success", "Failure [INSTALL_FAILED_OLDER_SDK: x]", "Success"], calls: calls)
        await installer.install([URL(filePath: "/tmp/a.apk"), URL(filePath: "/tmp/b.apk"), URL(filePath: "/tmp/c.apk")], serial: "emulator-5554")
        #expect(calls.all.count == 2)
        guard case .failed(let file, _, let code) = installer.state else {
            Issue.record("Expected a failure")
            return
        }
        #expect(file == "b.apk")
        #expect(code == "INSTALL_FAILED_OLDER_SDK")
    }

    @Test func refusesFilesThatAreNotApk() async {
        let calls = Calls()
        let installer = installer(outputs: [], calls: calls)
        await installer.install([URL(filePath: "/tmp/app.xapk")], serial: "emulator-5554")
        #expect(calls.all.isEmpty)
        guard case .failed(_, let reason, _) = installer.state else {
            Issue.record("Expected a failure")
            return
        }
        #expect(reason.contains(".apk"))
    }

    @Test func refusesWhileTheDeviceIsStillStarting() async {
        let calls = Calls()
        let installer = installer(outputs: [], calls: calls)
        await installer.install([URL(filePath: "/tmp/a.apk")], serial: nil)
        #expect(calls.all.isEmpty)
        guard case .failed(_, let reason, _) = installer.state else {
            Issue.record("Expected a failure")
            return
        }
        #expect(reason.contains("ยังเปิดไม่เสร็จ"))
    }
}
