package local.emuviewer.prototype

import java.io.File

/** The `key = value` files that Android uses for its settings. */
class PropertiesFile(text: String) {
    private val values: Map<String, String> = text.lineSequence()
        .filter { !it.startsWith("#") && it.contains("=") }
        .associate { line ->
            val key = line.substringBefore("=").trim()
            val value = line.substringAfter("=").trim()
            key to value
        }

    operator fun get(key: String): String? = values[key]

    companion object {
        fun read(file: File): PropertiesFile = PropertiesFile(file.readText())
    }
}

/** One emulator that runs now and answers on gRPC. */
class RunningEmulator(
    val deviceId: String,
    val displayName: String,
    val grpcPort: Int,
    val grpcToken: String, // Secret: never print it.
    val screenWidth: Int,
    val screenHeight: Int,
)

/**
 * Finds emulators that are already running. Read only: this prototype never starts or stops an emulator.
 * Every running emulator describes itself in a pid_NNN.ini file, in the same folders the Swift app reads.
 */
object RunningEmulators {
    private val home = File(System.getProperty("user.home"))
    private const val RUNNING_FOLDER_INSIDE_HOME = "Library/Caches/TemporaryItems/avd/running"
    private val runningFolders = listOf(
        File(home, "Library/Application Support/EmuViewer/emulator-home/$RUNNING_FOLDER_INSIDE_HOME"),
        File(home, RUNNING_FOLDER_INSIDE_HOME),
    )

    fun all(): List<RunningEmulator> =
        runningFolders.flatMap { emulatorsIn(it) }.distinctBy { it.deviceId }

    fun find(deviceId: String?): RunningEmulator {
        val emulators = all()
        if (emulators.isEmpty()) {
            throw AppError("ไม่มี emulator ที่เปิดอยู่ เปิดจาก EmuViewer ตัวเดิมก่อน แล้วค่อยเปิด prototype")
        }
        if (deviceId == null) {
            return emulators.first()
        }
        return emulators.firstOrNull { it.deviceId == deviceId }
            ?: throw AppError("$deviceId ไม่ได้เปิดอยู่ ตัวที่เปิดอยู่: ${emulators.joinToString { it.deviceId }}")
    }

    private fun emulatorsIn(folder: File): List<RunningEmulator> {
        val files = folder.listFiles { file -> file.name.startsWith("pid_") && file.extension == "ini" }
            ?: return emptyList() // No folder: nothing runs from it.
        return files.mapNotNull { emulatorFrom(it) }
    }

    private fun emulatorFrom(file: File): RunningEmulator? {
        val processId = file.nameWithoutExtension.removePrefix("pid_").toLongOrNull()
            ?: return null // Named like a pid file, but holds no process id.
        if (ProcessHandle.of(processId).isEmpty) {
            return null // Left behind by an emulator that has already stopped.
        }
        val details = PropertiesFile.read(file)
        val deviceId = details["avd.id"]
        val port = details["grpc.port"]?.toIntOrNull()
        val token = details["grpc.token"]
        val deviceFolder = details["avd.dir"]
        if (deviceId == null || port == null || token == null || deviceFolder == null) {
            return null // Still being written by an emulator that is starting, or started without gRPC.
        }
        val config = PropertiesFile.read(File(deviceFolder, "config.ini"))
        return RunningEmulator(
            deviceId = deviceId,
            displayName = details["avd.name"] ?: deviceId,
            grpcPort = port,
            grpcToken = token,
            screenWidth = config["hw.lcd.width"]?.toIntOrNull() ?: throw AppError("$deviceId ไม่บอกความกว้างจอ"),
            screenHeight = config["hw.lcd.height"]?.toIntOrNull() ?: throw AppError("$deviceId ไม่บอกความสูงจอ"),
        )
    }
}

class AppError(message: String) : Exception(message)
