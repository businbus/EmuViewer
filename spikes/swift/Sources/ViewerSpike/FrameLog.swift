import Foundation
import Synchronization

/// Records when frames arrived from the emulator and when they were really shown on the display.
final class FrameLog: Sendable {
    private struct Times {
        var received: [Double] = []
        var shown: [Double] = []
        var delays: [Double] = []
        var notShown = 0
    }

    private let times = Mutex(Times())

    func clear() {
        times.withLock { $0 = Times() }
    }

    func frameReceived(at time: Double) {
        times.withLock { $0.received.append(time) }
    }

    /// Metal reports time 0 for a frame that never reached the display.
    func frameShown(at time: Double, receivedAt: Double) {
        times.withLock {
            if time == 0 {
                $0.notShown += 1
                return
            }
            $0.shown.append(time)
            $0.delays.append(time - receivedAt)
        }
    }

    func shownDuringLastSecond(now: Double) -> Int {
        times.withLock { log in
            log.shown.reversed().prefix { $0 > now - 1 }.count
        }
    }

    func report() -> String {
        times.withLock { log in
            let delays = log.delays.map { $0 * 1000 }.sorted()
            return """
            received: \(Self.describe(log.received))
            shown:    \(Self.describe(log.shown))
            arrival to display: p50 \(Self.percentile(delays, 50)) ms, p99 \(Self.percentile(delays, 99)) ms
            frames that never reached the display: \(log.notShown)
            """
        }
    }

    private static func describe(_ unsorted: [Double]) -> String {
        guard unsorted.count > 1 else {
            return "not enough frames (\(unsorted.count))"
        }
        let times = unsorted.sorted()
        let gaps = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }
        let seconds = times[times.count - 1] - times[0]
        let rate = String(format: "%.1f", Double(gaps.count) / seconds)
        let late = gaps.filter { $0 > 25 }.count
        let latePercent = String(format: "%.2f", Double(late) * 100 / Double(gaps.count))
        let sorted = gaps.sorted()
        return "\(times.count) frames, \(rate) fps, gap p50 \(percentile(sorted, 50)) p90 \(percentile(sorted, 90)) "
            + "p99 \(percentile(sorted, 99)) max \(percentile(sorted, 100)) ms, over 25 ms: \(late) (\(latePercent)%)"
    }

    private static func percentile(_ sorted: [Double], _ percent: Int) -> String {
        guard !sorted.isEmpty else {
            return "-"
        }
        let index = (sorted.count - 1) * percent / 100
        return String(format: "%.1f", sorted[index])
    }
}
