import Foundation
import Testing
@testable import EmuViewer

struct ScreenRotationTests {
    @Test func switchesBetweenTwoWays() {
        #expect(ScreenRotation.none.toggled == .left)
        #expect(ScreenRotation.left.toggled == .none)
    }

    @Test func remembersTheTurnOfEachDevice() throws {
        let defaults = try #require(UserDefaults(suiteName: "ScreenRotationTests"))
        defer { defaults.removePersistentDomain(forName: "ScreenRotationTests") }

        ScreenRotation.left.save(for: "tablet", in: defaults)

        #expect(ScreenRotation.saved(for: "tablet", in: defaults) == .left)
        #expect(ScreenRotation.saved(for: "phone", in: defaults) == .none)
    }

    @Test func swapsTheShownSizeWhenSideways() {
        let size = CGSize(width: 800, height: 1280)

        #expect(ScreenRotation.left.shown(size) == CGSize(width: 1280, height: 800))
        #expect(ScreenRotation.none.shown(size) == size)
    }

    @Test func findsThePictureUnderTheWindowsTopLeftCorner() {
        let corner = CGPoint.zero

        #expect(ScreenRotation.none.picturePoint(under: corner) == CGPoint(x: 0, y: 0))
        #expect(ScreenRotation.left.picturePoint(under: corner) == CGPoint(x: 1, y: 0))
    }
}
