package emuviewer;

import java.io.IOException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Properties;

/** An emulator created in Android Studio (an AVD), with the screen size from its own settings. */
record VirtualDevice(String id, String displayName, int screenWidth, int screenHeight) {

    private static final Path AVD_DIR = Path.of(System.getProperty("user.home"), ".android", "avd");

    static List<VirtualDevice> findAll() throws IOException {
        List<VirtualDevice> devices = new ArrayList<>();
        if (!Files.isDirectory(AVD_DIR)) {
            return devices;
        }
        try (DirectoryStream<Path> files = Files.newDirectoryStream(AVD_DIR, "*.ini")) {
            for (Path file : files) {
                devices.add(read(file));
            }
        }
        devices.sort(Comparator.comparing(VirtualDevice::displayName));
        return devices;
    }

    /** NAME.ini only points to the device's folder. The settings are in config.ini in that folder. */
    private static VirtualDevice read(Path pointerFile) throws IOException {
        String id = pointerFile.getFileName().toString().replaceFirst("\\.ini$", "");
        String folder = readProperties(pointerFile).getProperty("path");
        if (folder == null) {
            throw new IOException("ไฟล์ " + pointerFile + " ไม่ได้บอกที่อยู่ของ emulator");
        }
        Properties settings = readProperties(Path.of(folder, "config.ini"));
        return new VirtualDevice(
                id,
                settings.getProperty("avd.ini.displayname", id),
                readSize(settings, "hw.lcd.width", id),
                readSize(settings, "hw.lcd.height", id));
    }

    private static int readSize(Properties settings, String key, String id) throws IOException {
        String value = settings.getProperty(key);
        if (value == null) {
            throw new IOException("emulator " + id + " ไม่ได้ตั้งค่า " + key + " ใน config.ini");
        }
        return Integer.parseInt(value.trim());
    }

    static Properties readProperties(Path file) throws IOException {
        Properties properties = new Properties();
        try (var reader = Files.newBufferedReader(file)) {
            properties.load(reader);
        }
        return properties;
    }

    /** The text shown when choosing a device. */
    @Override
    public String toString() {
        return displayName + "  –  " + screenWidth + "×" + screenHeight;
    }
}
