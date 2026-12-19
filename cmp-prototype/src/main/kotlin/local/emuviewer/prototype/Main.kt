package local.emuviewer.prototype

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.jetbrains.skia.EncodedImageFormat
import java.io.File
import kotlin.system.exitProcess

private const val SETTLE_MILLISECONDS = 4_000L
private const val SNAPSHOT_WAIT_MILLISECONDS = 10_000L
private const val TAP_SETTLE_MILLISECONDS = 2_500L
private const val MAX_WINDOW_HEIGHT = 860f
private const val MAX_WINDOW_WIDTH = 960f

fun main(arguments: Array<String>) {
    val options = LaunchOptions(arguments)
    val snapshotPath = options.snapshotPath
    if (snapshotPath != null) {
        System.setProperty("java.awt.headless", "true") // No window and no Dock icon.
        SnapshotRun(options.deviceId, File(snapshotPath), options.tap).run()
        return
    }
    WindowRun(options).run()
}

/** Connects to a running emulator for as long as the window is open. */
private class WindowRun(private val options: LaunchOptions) {
    fun run() {
        val emulator = RunningEmulators.find(options.deviceId)
        val log = FrameLog()
        val frames = ScreenFrames(emulator.screenWidth, emulator.screenHeight, log)
        val connection = EmulatorConnection(emulator)
        val measuring = options.secondsToMeasure

        application {
            var problem: String? by remember { mutableStateOf(null) }
            LaunchedEffect(Unit) {
                connection.start(frames) { reason -> problem = "$reason ปิดหน้าต่างนี้แล้วเปิดใหม่อีกครั้ง" }
            }
            if (measuring != null) {
                LaunchedEffect(Unit) { measure(emulator, frames, connection, log, measuring) }
            }
            Window(
                onCloseRequest = {
                    connection.close()
                    exitApplication()
                },
                title = "${emulator.displayName} (CMP prototype)",
                state = rememberWindowState(size = windowSize(emulator)),
                alwaysOnTop = measuring != null, // macOS draws nothing for a covered window, which would spoil the result.
            ) {
                DeviceWindowContent(frames, connection, problem)
            }
        }
    }

    private suspend fun measure(
        emulator: RunningEmulator, frames: ScreenFrames, input: DeviceInput, log: FrameLog, seconds: Double,
    ) {
        delay(SETTLE_MILLISECONDS) // Let the window settle.
        if (frames.latest == null) {
            println("No picture arrived from the emulator, so there is nothing to measure")
            exitProcess(1)
        }
        log.restart(keepingSeconds = seconds + 10)
        withContext(Dispatchers.IO) { SmoothnessTest(emulator, input).drag(seconds) }
        println(log.report())
        exitProcess(0)
    }

    /** Fits the device's shape into a window that fits on a laptop screen. */
    private fun windowSize(emulator: RunningEmulator): DpSize {
        val shape = emulator.screenWidth.toFloat() / emulator.screenHeight
        val height = minOf(MAX_WINDOW_HEIGHT, MAX_WINDOW_WIDTH / shape)
        return DpSize((height * shape).dp, height.dp)
    }
}

/** Draws the window's content once, off screen, into a PNG file. Used to check the picture without showing a window. */
private class SnapshotRun(private val deviceId: String?, private val output: File, private val tap: Pair<Int, Int>?) {
    fun run() {
        val emulator = RunningEmulators.find(deviceId)
        val frames = ScreenFrames(emulator.screenWidth, emulator.screenHeight, FrameLog())
        EmulatorConnection(emulator).use { connection ->
            var problem: String? = null
            connection.start(frames) { reason -> problem = reason }
            waitForPicture(frames)
            if (tap != null) {
                connection.touch(tap.first, tap.second, pressed = true)
                connection.touch(tap.first, tap.second, pressed = false)
                Thread.sleep(TAP_SETTLE_MILLISECONDS) // Let the device react before the picture is taken.
            }
            val width = emulator.screenWidth / 2
            val height = emulator.screenHeight / 2
            val scene = ImageComposeScene(width, height, Density(1f)) {
                DeviceWindowContent(frames, input = null, problem = problem)
            }
            scene.render() // The first pass lays out; the second draws the picture.
            val image = scene.render()
            val png = image.encodeToData(EncodedImageFormat.PNG)
                ?: throw AppError("แปลงภาพเป็น PNG ไม่ได้")
            output.writeBytes(png.bytes)
            scene.close()
            println("Saved ${width}x$height to ${output.path}")
        }
        exitProcess(0) // gRPC threads would keep the program alive otherwise.
    }

    private fun waitForPicture(frames: ScreenFrames) {
        val deadline = System.currentTimeMillis() + SNAPSHOT_WAIT_MILLISECONDS
        while (frames.latest == null) {
            if (System.currentTimeMillis() > deadline) {
                throw AppError("ไม่มีภาพมาจาก emulator ภายใน ${SNAPSHOT_WAIT_MILLISECONDS / 1000} วินาที")
            }
            Thread.sleep(50)
        }
    }
}
