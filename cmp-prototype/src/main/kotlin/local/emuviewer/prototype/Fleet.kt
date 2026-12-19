package local.emuviewer.prototype

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** The emulators of this Mac and which of them run now. The windows and the menus all read from here. */
class Fleet {
    var devices: List<VirtualDevice> by mutableStateOf(emptyList())
        private set
    var running: List<RunningEmulator> by mutableStateOf(emptyList())
        private set
    var problem: String? by mutableStateOf(null)
        private set

    /** The devices that have a screen window open now, by id. */
    val openScreens = mutableStateListOf<String>()

    val runningCount: Int get() = running.size

    fun refresh() {
        try {
            devices = DeviceCatalog.all()
            running = RunningEmulators.all()
            problem = null
        } catch (error: AppError) {
            problem = error.message
        }
    }

    fun isRunning(deviceId: String): Boolean = running.any { it.deviceId == deviceId }

    fun runningEmulator(deviceId: String): RunningEmulator? = running.firstOrNull { it.deviceId == deviceId }

    /** Opens the screen window of a running device, or brings nothing new if it is already open. */
    fun showScreen(deviceId: String) {
        if (deviceId in openScreens) {
            return // Intentional no-op: one window per device.
        }
        openScreens.add(deviceId)
    }

    fun closeScreen(deviceId: String) {
        openScreens.remove(deviceId)
    }
}

/** One device screen window: the picture, the touches and the reason it ended, if it did. */
class ScreenSession(emulator: RunningEmulator) : AutoCloseable {
    val log = FrameLog()
    val frames = ScreenFrames(emulator.screenWidth, emulator.screenHeight, log)
    val connection = EmulatorConnection(emulator)
    var problem: String? by mutableStateOf(null)
        private set

    fun start() {
        connection.start(frames) { reason -> problem = "$reason ปิดหน้าต่างนี้แล้วเปิดใหม่อีกครั้ง" }
    }

    override fun close() = connection.close()
}
