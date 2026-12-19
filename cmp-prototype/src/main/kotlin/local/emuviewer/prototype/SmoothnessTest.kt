package local.emuviewer.prototype

import java.util.concurrent.locks.LockSupport

/** Options from the command line, the same as the Swift app: `-device AGS6_API_29 -measure 20 -snapshot out.png`. */
class LaunchOptions(arguments: Array<String>) {
    private val values: Map<String, String> = arguments.toList()
        .chunked(2)
        .filter { it.size == 2 && it[0].startsWith("-") }
        .associate { it[0].removePrefix("-") to it[1] }

    val deviceId: String? get() = values["device"]
    val secondsToMeasure: Double? get() = values["measure"]?.toDoubleOrNull()?.takeIf { it > 0 }

    /** Saves one picture of the window to this PNG file and quits, without opening a window. */
    val snapshotPath: String? get() = values["snapshot"]

    /** `-snapshot-list /tmp/list` saves the device list as /tmp/list-light.png and /tmp/list-dark.png, then quits. */
    val listSnapshotPrefix: String? get() = values["snapshot-list"]

    /** `-tap 272,856`: with -snapshot, touches this device pixel first, to check that touches arrive. */
    val tap: Pair<Int, Int>? get() {
        val parts = values["tap"]?.split(",")?.mapNotNull { it.trim().toIntOrNull() }
        if (parts == null || parts.size != 2) {
            return null
        }
        return parts[0] to parts[1]
    }
}

/**
 * Drags up and down without stopping, so that the picture changes on every frame, then prints how smoothly the
 * window drew it. Same steps as the Swift app's SmoothnessTest, so the results can be compared.
 */
class SmoothnessTest(private val emulator: RunningEmulator, private val input: DeviceInput) {
    fun drag(seconds: Double) {
        val x = emulator.screenWidth / 2
        val top = emulator.screenHeight * 3 / 10
        val bottom = emulator.screenHeight * 7 / 10
        var y = bottom
        var direction = -1
        val end = System.nanoTime() + (seconds * NANOS_PER_SECOND).toLong()
        var next = System.nanoTime()

        while (System.nanoTime() < end) {
            input.touch(x, y, pressed = true)
            y += direction * PIXELS_PER_STEP
            if (y <= top || y >= bottom) {
                direction = -direction
            }
            next += STEP_NANOS
            LockSupport.parkNanos(next - System.nanoTime()) // Sleeps to an exact time, unlike coroutine delay.
        }
        input.touch(x, y, pressed = false)
    }

    private companion object {
        const val NANOS_PER_SECOND = 1_000_000_000.0
        const val STEP_NANOS = 8_000_000L
        const val PIXELS_PER_STEP = 8
    }
}
