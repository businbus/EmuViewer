import Foundation
import Testing
@testable import EmuViewer

struct AndroidSDKTests {
    private let home = URL(filePath: "/Users/someone")

    @Test func aChosenFolderWinsOverEverythingElse() {
        let folder = AndroidSDK.locateFolder(saved: "/chosen/sdk", environment: ["ANDROID_HOME": "/tmp"], home: home)
        #expect(folder.path == "/chosen/sdk")
    }

    @Test func theEnvironmentComesNextIfThatFolderExists() {
        let folder = AndroidSDK.locateFolder(saved: nil, environment: ["ANDROID_HOME": "/tmp"], home: home)
        #expect(folder.path == "/tmp")
    }

    @Test func aMissingEnvironmentFolderIsSkipped() {
        let folder = AndroidSDK.locateFolder(saved: "", environment: ["ANDROID_HOME": "/nonexistent/sdk"], home: home)
        #expect(folder.path == "/Users/someone/Library/Android/sdk")
    }

    @Test func missingToolsAreReportedByTheirFiles() throws {
        let sdk = try TemporarySDK()
        try sdk.install(.platformTools)

        #expect(Set(sdk.value.missingTools) == [.emulator, .commandLineTools])
        #expect(sdk.value.has(.platformTools))
    }

    @Test func javaIsFoundThroughJavaHome() throws {
        let java = FileManager.default.temporaryDirectory.appending(path: "emuviewer-java-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: java) }
        try FileManager.default.createDirectory(at: java.appending(path: "bin"), withIntermediateDirectories: true)
        let tool = java.appending(path: "bin/java")
        try "#!/bin/sh\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

        #expect(JavaLocator.javaHome(environment: ["JAVA_HOME": java.path]) == java)
    }
}

/// An SDK folder made for one test.
final class TemporarySDK {
    let folder = FileManager.default.temporaryDirectory.appending(path: "emuviewer-sdk-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    var value: AndroidSDK { AndroidSDK(folder: folder) }

    /// Puts an executable file where the tool's file is, with this script in it.
    func install(_ tool: SDKTool, script: String = "#!/bin/sh\nexit 0\n") throws {
        let file = value.url(of: tool)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try script.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
}
