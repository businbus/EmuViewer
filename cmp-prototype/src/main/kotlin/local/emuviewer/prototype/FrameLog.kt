package local.emuviewer.prototype

/**
 * Remembers when frames arrived from the emulator and when the window drew them. Same report as the Swift app's
 * FrameLog, so the two can be compared. One difference: Compose does not say when a picture reached the display,
 * so "shown" here is the moment Compose drew it, which is a little earlier.
 */
class FrameLog {
    private var secondsKept = 1.0
    private val received = ArrayDeque<Double>()
    private val shown = ArrayDeque<Double>()
    private val delays = ArrayDeque<Double>()

    @Synchronized
    fun restart(keepingSeconds: Double) {
        secondsKept = keepingSeconds
        received.clear()
        shown.clear()
        delays.clear()
    }

    @Synchronized
    fun frameReceived(at: Double) {
        received.addLast(at)
        while (received.first() <= at - secondsKept) {
            received.removeFirst()
        }
    }

    @Synchronized
    fun frameShown(at: Double, receivedAt: Double) {
        shown.addLast(at)
        delays.addLast(at - receivedAt)
        while (shown.first() <= at - secondsKept) {
            shown.removeFirst()
            delays.removeFirst()
        }
    }

    @Synchronized
    fun framesPerSecond(now: Double): Int = shown.count { it > now - 1 }

    @Synchronized
    fun report(): String {
        val sortedDelays = delays.map { it * 1000 }.sorted()
        return """
            received: ${describe(received.toList())}
            shown:    ${describe(shown.toList())}
            arrival to draw: p50 ${percentile(sortedDelays, 50)} ms, p99 ${percentile(sortedDelays, 99)} ms
        """.trimIndent()
    }

    private fun describe(unsorted: List<Double>): String {
        if (unsorted.size < 2) {
            return "not enough frames (${unsorted.size})"
        }
        val times = unsorted.sorted()
        val gaps = times.zipWithNext { earlier, later -> (later - earlier) * 1000 }
        val seconds = times.last() - times.first()
        val rate = "%.1f".format(gaps.size / seconds)
        val late = gaps.count { it > 25 }
        val latePercent = "%.2f".format(late * 100.0 / gaps.size)
        val sorted = gaps.sorted()
        return "${times.size} frames, $rate fps, gap p50 ${percentile(sorted, 50)} p90 ${percentile(sorted, 90)} " +
            "p99 ${percentile(sorted, 99)} max ${percentile(sorted, 100)} ms, over 25 ms: $late ($latePercent%)"
    }

    private fun percentile(sorted: List<Double>, percent: Int): String {
        if (sorted.isEmpty()) {
            return "-"
        }
        val index = (sorted.size - 1) * percent / 100
        return "%.1f".format(sorted[index])
    }

    companion object {
        /** Seconds on a clock that only moves forward, like CACurrentMediaTime in the Swift app. */
        fun now(): Double = System.nanoTime() / 1_000_000_000.0
    }
}
