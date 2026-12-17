import Testing
@testable import EmuViewer

struct SDKManagerScannerTests {
    @Test func progressLinesAreOutputOnly() {
        var scanner = SDKManagerScanner()

        let events = scanner.feed("[=====     ] 45% Downloading x\r[======    ] 50% Downloading x\r")

        #expect(events == [
            .output("[=====     ] 45% Downloading x\n"),
            .output("[======    ] 50% Downloading x\n"),
        ])
    }

    @Test func aQuestionWithoutALineBreakIsFoundAndCarriesTheLicense() {
        var scanner = SDKManagerScanner()
        _ = scanner.feed("License android-sdk-license:\n---------\nTerms of use\n---------\n")

        let events = scanner.feed("Accept? (y/N): ")

        #expect(events == [.question("License android-sdk-license:\n---------\nTerms of use\n---------\nAccept? (y/N): ")])
    }

    @Test func aQuestionSplitBetweenTwoChunksIsStillFound() {
        var scanner = SDKManagerScanner()
        #expect(scanner.feed("Review licenses that have not been accepted (y/").isEmpty)

        let events = scanner.feed("N)? ")

        #expect(events == [.question("Review licenses that have not been accepted (y/N)? ")])
    }

    @Test func textAfterAQuestionStartsFresh() {
        var scanner = SDKManagerScanner()
        _ = scanner.feed("Terms\nAccept? (y/N): ")

        let events = scanner.feed("All SDK package licenses accepted.\nNext\nAccept? (y/N): ")

        #expect(events.last == .question("All SDK package licenses accepted.\nNext\nAccept? (y/N): "))
    }

    @Test func licenseTextDropsTheQuestionAndWarnings() {
        let question = "Warning: License for package X not accepted.\nLicense android-sdk-license:\n---\nTerms\n---\nAccept? (y/N): "
        #expect(AndroidInstaller.licenseText(from: question) == "License android-sdk-license:\n---\nTerms\n---")
    }
}
