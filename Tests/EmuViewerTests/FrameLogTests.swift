import Testing
@testable import EmuViewer

struct FrameLogTests {
    @Test func countsOnlyTheLastSecond() {
        let log = FrameLog()
        for frame in 0..<180 {
            let time = 100 + Double(frame) / 60
            log.frameShown(at: time, receivedAt: time - 0.01)
        }
        #expect((59...61).contains(log.framesPerSecond(now: 103)))
        #expect(log.framesPerSecond(now: 110) == 0)
    }

    @Test func framesThatWereNeverShownDoNotCount() {
        let log = FrameLog()
        log.frameShown(at: 0, receivedAt: 5)
        #expect(log.framesPerSecond(now: 0.5) == 0)
    }
}
