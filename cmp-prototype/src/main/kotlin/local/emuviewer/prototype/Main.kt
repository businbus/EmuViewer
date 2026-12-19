package local.emuviewer.prototype

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.ApplicationScope
import androidx.compose.ui.window.Tray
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
private const val REFRESH_MILLISECONDS = 2_000L
private const val SNAPSHOT_WAIT_MILLISECONDS = 10_000L
private const val TAP_SETTLE_MILLISECONDS = 2_500L
private const val MAX_WINDOW_HEIGHT = 860f
private const val MAX_WINDOW_WIDTH = 960f
private val LIST_WINDOW_SIZE = DpSize(560.dp, 520.dp)

fun main(arguments: Array<String>) {
    val options = LaunchOptions(arguments)
    val snapshotPath = options.snapshotPath
    val listSnapshotPrefix = options.listSnapshotPrefix
    if (snapshotPath != null || listSnapshotPrefix != null) {
        System.setProperty("java.awt.headless", "true") // No window and no Dock icon.
    }
    if (snapshotPath != null) {
        SnapshotRun(options.deviceId, File(snapshotPath), options.tap).run()
        return
    }
    if (listSnapshotPrefix != null) {
        ListSnapshotRun(listSnapshotPrefix).run()
        return
    }
    // Both must be set before AWT starts.
    System.setProperty("apple.awt.enableTemplateImages", "true") // The Mac recolours the menu bar icon.
    System.setProperty("apple.laf.useScreenMenuBar", "true") // Window menus go to the top of the screen.
    AppRun(options).run()
}

/** The app: an icon at the top right, the device list, and one window per device screen. */
private class AppRun(private val options: LaunchOptions) {
    private val fleet = Fleet()

    fun run() {
        fleet.refresh()
        val measuring = options.secondsToMeasure
        options.deviceId?.let { fleet.showScreen(it) }

        application {
            var isListOpen by remember { mutableStateOf(options.deviceId == null) }
            val commands = AppCommands(showDeviceList = { isListOpen = true }, quit = ::exitApplication)
            LaunchedEffect(Unit) {
                while (true) {
                    delay(REFRESH_MILLISECONDS)
                    fleet.refresh()
                }
            }

            Tray(
                icon = TrayIconPicture.make(fleet.runningCount),
                tooltip = "EmuViewer (CMP prototype)",
                menu = { TrayMenu(fleet, commands) },
            )
            if (isListOpen) {
                Window(
                    onCloseRequest = { isListOpen = false }, // The app stays in the menu bar.
                    title = "อุปกรณ์",
                    state = rememberWindowState(size = LIST_WINDOW_SIZE),
                ) {
                    AppMenuBar(commands, closeWindow = { isListOpen = false })
                    AppTheme { DeviceListScreen(fleet) }
                }
            }
            for (deviceId in fleet.openScreens.toList()) {
                key(deviceId) { DeviceScreenWindow(deviceId, commands, measuring) }
            }
        }
    }

    @Composable
    private fun ApplicationScope.DeviceScreenWindow(deviceId: String, commands: AppCommands, measuring: Double?) {
        val emulator = remember(deviceId) { fleet.runningEmulator(deviceId) }
        if (emulator == null) {
            LaunchedEffect(deviceId) { fleet.closeScreen(deviceId) } // Stopped before the window could open.
            return
        }
        val session = remember(deviceId) { ScreenSession(emulator) }
        LaunchedEffect(session) { session.start() }
        DisposableEffect(session) { onDispose { session.close() } }
        if (measuring != null) {
            LaunchedEffect(session) { measure(emulator, session, measuring) }
        }
        val close = { fleet.closeScreen(deviceId) }
        Window(
            onCloseRequest = close,
            title = emulator.displayName,
            state = rememberWindowState(size = windowSize(emulator)),
            alwaysOnTop = measuring != null, // macOS draws nothing for a covered window, which would spoil the result.
        ) {
            AppMenuBar(commands, closeWindow = close)
            DeviceWindowContent(session.frames, session.connection, session.problem)
        }
    }

    private suspend fun measure(emulator: RunningEmulator, session: ScreenSession, seconds: Double) {
        delay(SETTLE_MILLISECONDS) // Let the window settle.
        if (session.frames.latest == null) {
            println("No picture arrived from the emulator, so there is nothing to measure")
            exitProcess(1)
        }
        session.log.restart(keepingSeconds = seconds + 10)
        withContext(Dispatchers.IO) { SmoothnessTest(emulator, session.connection).drag(seconds) }
        println(session.log.report())
        exitProcess(0)
    }

    /** Fits the device's shape into a window that fits on a laptop screen. */
    private fun windowSize(emulator: RunningEmulator): DpSize {
        val shape = emulator.screenWidth.toFloat() / emulator.screenHeight
        val height = minOf(MAX_WINDOW_HEIGHT, MAX_WINDOW_WIDTH / shape)
        return DpSize((height * shape).dp, height.dp)
    }
}

/** Saves a composable as a PNG without opening a window. */
private object OffScreen {
    fun save(output: File, width: Int, height: Int, scale: Float, content: @Composable () -> Unit) {
        val scene = ImageComposeScene(width, height, Density(scale), content = content)
        scene.render() // The first pass lays out; the second draws.
        val image = scene.render()
        val png = image.encodeToData(EncodedImageFormat.PNG) ?: throw AppError("แปลงภาพเป็น PNG ไม่ได้")
        output.writeBytes(png.bytes)
        scene.close()
        println("Saved ${width}x$height to ${output.path}")
    }
}

/** Draws the device list, light and dark, the way the window would show it. */
private class ListSnapshotRun(private val prefix: String) {
    fun run() {
        val fleet = Fleet()
        fleet.refresh()
        val scale = 2f // Retina.
        val width = (LIST_WINDOW_SIZE.width.value * scale).toInt()
        val height = (LIST_WINDOW_SIZE.height.value * scale).toInt()
        OffScreen.save(File("$prefix-light.png"), width, height, scale) { AppTheme(dark = false) { DeviceListScreen(fleet) } }
        OffScreen.save(File("$prefix-dark.png"), width, height, scale) { AppTheme(dark = true) { DeviceListScreen(fleet) } }
        exitProcess(0)
    }
}

/** Draws the device screen once, off screen, into a PNG file. Used to check the picture without showing a window. */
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
            OffScreen.save(output, emulator.screenWidth / 2, emulator.screenHeight / 2, 1f) {
                DeviceWindowContent(frames, input = null, problem = problem)
            }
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
