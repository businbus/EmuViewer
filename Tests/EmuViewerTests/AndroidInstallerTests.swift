import CryptoKit
import Foundation
import Testing
@testable import EmuViewer

/// These run the installer against a small shell script that behaves like sdkmanager, so nothing is downloaded.
@MainActor
struct AndroidInstallerTests {
    private static let choice = AndroidChoice(packagePath: "system-images;android-35;default;arm64-v8a", api: 35, sizeBytes: 0)

    /// Asks for the license like sdkmanager does, then "installs" every package by making its folder.
    private static let askingScript = """
    #!/bin/sh
    root="${1#--sdk_root=}"
    shift
    printf 'Warning: License for package X not accepted.\\n'
    printf 'Review licenses that have not been accepted (y/N)? '
    read review
    printf '\\nLicense android-sdk-license:\\n-------\\nTHE TERMS\\n-------\\nAccept? (y/N): '
    read accept
    if [ "$accept" != "y" ]; then echo "Skipping"; exit 1; fi
    printf '[=====     ] 45%% Downloading x\\r'
    for package in "$@"; do
      folder="$root/$(echo "$package" | tr ';' '/')"
      mkdir -p "$folder"
      echo done > "$folder/package.xml"
    done
    printf '[==========] 100%% Unzipping...\\r'
    exit 0
    """

    private func installer(for sdk: TemporarySDK, java: URL? = URL(filePath: "/usr")) -> AndroidInstaller {
        AndroidInstaller(makeSDK: { sdk.value }, findJava: { java }, installsImagesDirectly: false)
    }

    private func imageFolder(_ sdk: TemporarySDK) -> URL {
        sdk.folder.appending(path: "system-images/android-35/default/arm64-v8a")
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        Issue.record("Timed out waiting")
    }

    @Test func installsAfterTheUserAcceptsTheLicense() async throws {
        let sdk = try TemporarySDK()
        try sdk.install(.commandLineTools, script: Self.askingScript)
        let installer = installer(for: sdk)

        installer.install(Self.choice)
        try await wait { installer.phase != .working }

        guard case .askingLicense(let text) = installer.phase else {
            Issue.record("Expected the license question, got \(installer.phase)")
            return
        }
        #expect(text.contains("THE TERMS"))
        #expect(!FileManager.default.fileExists(atPath: imageFolder(sdk).path)) // Nothing before the user accepts.

        installer.answerLicense(accepted: true)
        try await wait { installer.phase == .done }

        #expect(FileManager.default.fileExists(atPath: imageFolder(sdk).appending(path: "package.xml").path))
        #expect(installer.completedCount == 1)
        #expect(installer.lastInstalledImageID == "android-35/default/arm64-v8a")
    }

    @Test func notAcceptingInstallsNothingAndIsNotAFailure() async throws {
        let sdk = try TemporarySDK()
        try sdk.install(.commandLineTools, script: Self.askingScript)
        let installer = installer(for: sdk)

        installer.install(Self.choice)
        try await wait { installer.phase != .working }
        installer.answerLicense(accepted: false)
        try await wait { installer.phase == .idle }

        #expect(installer.job == nil)
        #expect(installer.completedCount == 0)
        #expect(!FileManager.default.fileExists(atPath: imageFolder(sdk).path))
    }

    @Test func aLostConnectionIsExplainedAndLeavesNothingBehind() async throws {
        let sdk = try TemporarySDK()
        let script = """
        #!/bin/sh
        root="${1#--sdk_root=}"
        mkdir -p "$root/system-images/android-35/default/arm64-v8a"
        mkdir -p "$root/.temp" && echo partial > "$root/.temp/file"
        echo "java.net.UnknownHostException: dl.google.com"
        exit 1
        """
        try sdk.install(.commandLineTools, script: script)
        let installer = installer(for: sdk)

        installer.install(Self.choice)
        try await wait { installer.phase != .working }

        #expect(installer.phase == .failed("การเชื่อมต่อหลุด เช็กอินเทอร์เน็ตแล้วลองใหม่"))
        #expect(!FileManager.default.fileExists(atPath: sdk.folder.appending(path: "system-images").path))
        #expect(!FileManager.default.fileExists(atPath: sdk.folder.appending(path: ".temp/file").path))
    }

    @Test func cancellingStopsSdkmanagerAndRemovesWhatItStarted() async throws {
        let sdk = try TemporarySDK()
        let script = """
        #!/bin/sh
        root="${1#--sdk_root=}"
        mkdir -p "$root/system-images/android-35/default/arm64-v8a"
        mkdir -p "$root/.sdk/unzips" "$root/.sdk/objects" && echo partial > "$root/.sdk/objects/file"
        printf '[==        ] 20%% Downloading x\\r'
        exec sleep 30
        """
        try sdk.install(.commandLineTools, script: script)
        let installer = installer(for: sdk)

        installer.install(Self.choice)
        try await wait { installer.percent == 20 }
        #expect(installer.stage == .downloading)
        await installer.cancelAndWait()

        #expect(installer.phase == .idle)
        #expect(!FileManager.default.fileExists(atPath: sdk.folder.appending(path: "system-images").path))
        #expect(!FileManager.default.fileExists(atPath: sdk.folder.appending(path: ".sdk").path))
    }

    @Test func aFailedInstallCanBeTriedAgain() async throws {
        let sdk = try TemporarySDK()
        try sdk.install(.commandLineTools, script: "#!/bin/sh\necho boom\nexit 1\n")
        let installer = installer(for: sdk)

        installer.install(Self.choice)
        try await wait { installer.phase != .working }
        #expect(installer.phase == .failed("sdkmanager ล้มเหลว: boom"))

        try sdk.install(.commandLineTools, script: Self.askingScript)
        installer.retry()
        try await wait { installer.phase != .working }

        guard case .askingLicense = installer.phase else {
            Issue.record("The second try did not start")
            return
        }
        installer.cancel()
    }

    @Test func withoutJavaTheUserIsToldWhatToInstall() async throws {
        let sdk = try TemporarySDK()
        try sdk.install(.commandLineTools)
        let installer = installer(for: sdk, java: nil)

        installer.install(Self.choice)
        try await wait { installer.phase != .working }

        guard case .failed(let message) = installer.phase else {
            Issue.record("Expected a failure")
            return
        }
        #expect(message.contains("Java"))
    }

    @Test func aDownloadWithTheWrongChecksumIsRefused() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "emuviewer-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("hello".utf8).write(to: file)
        let hello = Insecure.SHA1.hash(data: Data("hello".utf8)).map { String(format: "%02x", $0) }.joined()

        try AndroidInstaller.verify(file, sha1: hello)
        #expect(throws: AppError.self) { try AndroidInstaller.verify(file, sha1: "0000") }
    }

    @Test func commandLineToolsEndUpWhereSdkmanagerExpectsThem() throws {
        let sdk = try TemporarySDK()
        let unpacked = sdk.folder.appending(path: "work/unpacked")
        try FileManager.default.createDirectory(at: unpacked.appending(path: "cmdline-tools/bin"), withIntermediateDirectories: true)
        try "x".write(to: unpacked.appending(path: "cmdline-tools/bin/sdkmanager"), atomically: true, encoding: .utf8)

        try AndroidInstaller.moveCommandLineTools(from: unpacked, into: sdk.value)

        #expect(FileManager.default.fileExists(atPath: sdk.folder.appending(path: "cmdline-tools/latest/bin/sdkmanager").path))
    }
}
