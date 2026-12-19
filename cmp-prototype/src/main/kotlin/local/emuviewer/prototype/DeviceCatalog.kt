package local.emuviewer.prototype

import java.io.File

/** An emulator made in Android Studio (an AVD), with what the list shows about it. Read only. */
class VirtualDevice(
    val id: String,
    val displayName: String,
    val screenWidth: Int,
    val screenHeight: Int,
    val densityDpi: Int,
    val ramMb: Int,
    val androidApi: Int?,
) {
    /** The name often says the version already, as in "Huawei AGS6 (Android 10)". Then it is not said twice. */
    val detailLine: String
        get() {
            val android = AndroidRelease.name(androidApi)
            val showsAndroid = !displayName.contains("Android", ignoreCase = true)
            val parts = listOfNotNull(
                android.takeIf { showsAndroid },
                "$screenWidth×$screenHeight",
                "$densityDpi dpi",
                "RAM ${ramMb / 1024} GB",
            )
            return parts.joinToString(", ")
        }
}

/** The emulators of this Mac: every NAME.ini in ~/.android/avd points to a folder with the settings. */
object DeviceCatalog {
    private val folder = File(System.getProperty("user.home"), ".android/avd")
    private const val DEFAULT_DPI = 160
    private const val DEFAULT_RAM_MB = 2048

    fun all(): List<VirtualDevice> {
        val pointerFiles = folder.listFiles { file -> file.extension == "ini" }
            ?: return emptyList() // No AVD has ever been made on this Mac.
        return pointerFiles.map { read(it) }.sortedBy { it.displayName.lowercase() }
    }

    private fun read(pointerFile: File): VirtualDevice {
        val id = pointerFile.nameWithoutExtension
        val pointer = PropertiesFile.read(pointerFile)
        val deviceFolder = pointer["path"] ?: throw AppError("file ${pointerFile.path} ไม่ได้บอกที่อยู่ของ emulator")
        val settings = PropertiesFile.read(File(deviceFolder, "config.ini"))
        return VirtualDevice(
            id = id,
            displayName = settings["avd.ini.displayname"] ?: id,
            screenWidth = requiredSize(settings, "hw.lcd.width", id),
            screenHeight = requiredSize(settings, "hw.lcd.height", id),
            densityDpi = settings["hw.lcd.density"]?.toIntOrNull() ?: DEFAULT_DPI,
            ramMb = settings["hw.ramSize"]?.toIntOrNull() ?: DEFAULT_RAM_MB,
            androidApi = apiLevel(pointer["target"]),
        )
    }

    private fun requiredSize(settings: PropertiesFile, key: String, id: String): Int =
        settings[key]?.toIntOrNull()?.takeIf { it > 0 } ?: throw AppError("emulator $id ไม่ได้ตั้งค่า $key ใน config.ini")

    /** "target = android-29" or "android-37.0" gives 29 or 37. */
    private fun apiLevel(target: String?): Int? =
        target?.removePrefix("android-")?.substringBefore(".")?.toIntOrNull()
}

/** The Android version names for the API levels, because the settings only hold the level. */
object AndroidRelease {
    private val versions = mapOf(
        21 to "5.0", 22 to "5.1", 23 to "6", 24 to "7", 25 to "7.1", 26 to "8", 27 to "8.1", 28 to "9", 29 to "10",
        30 to "11", 31 to "12", 32 to "12L", 33 to "13", 34 to "14", 35 to "15", 36 to "16", 37 to "17",
    )

    fun name(api: Int?): String {
        if (api == null) {
            return "ไม่ทราบเวอร์ชัน"
        }
        val version = versions[api] ?: return "API $api"
        return "Android $version (API $api)"
    }
}
