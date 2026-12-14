package emuviewer;

import java.io.IOException;
import java.net.ServerSocket;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.TimeUnit;

/**
 * The emulator running in the background with its own window hidden. Its own window stays grey on
 * this Mac when the GPU is used, so this app shows the picture instead.
 */
final class EmulatorProcess {

    private static final Path HOME = Path.of(System.getProperty("user.home"));
    private static final Path SDK = HOME.resolve("Library/Android/sdk");
    private static final Path RUNNING_DIR = HOME.resolve("Library/Caches/TemporaryItems/avd/running");
    private static final Path LOG = HOME.resolve("Library/Logs/EmuViewer-emulator.log");
    private static final int START_TIMEOUT_SECONDS = 60;
    private static final int STOP_TIMEOUT_SECONDS = 30;

    private final ProcessHandle process;
    private final boolean startedHere;
    private final int grpcPort;
    private final String grpcToken;
    private final String adbSerial;

    private EmulatorProcess(ProcessHandle process, boolean startedHere, Properties details) {
        this.process = process;
        this.startedHere = startedHere;
        this.grpcPort = Integer.parseInt(details.getProperty("grpc.port"));
        this.grpcToken = details.getProperty("grpc.token");
        this.adbSerial = "emulator-" + details.getProperty("port.serial");
    }

    static EmulatorProcess attachOrStart(VirtualDevice device) throws IOException, InterruptedException {
        EmulatorProcess running = findRunning(device, false);
        if (running != null) {
            return running;
        }
        start(device);

        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(START_TIMEOUT_SECONDS);
        while (System.nanoTime() < deadline) {
            EmulatorProcess started = findRunning(device, true);
            if (started != null) {
                return started;
            }
            Thread.sleep(200);
        }
        throw new IOException("emulator ไม่เปิดภายใน " + START_TIMEOUT_SECONDS + " วินาที ดู log ที่ " + LOG);
    }

    private static void start(VirtualDevice device) throws IOException {
        List<String> command = List.of(
                SDK.resolve("emulator/emulator").toString(),
                "-avd", device.id(),
                "-gpu", "host",
                "-qt-hide-window",
                "-no-snapshot",
                "-grpc", String.valueOf(findFreePort()),
                "-grpc-use-token");
        new ProcessBuilder(command)
                .redirectErrorStream(true)
                .redirectOutput(LOG.toFile())
                .start();
    }

    private static int findFreePort() throws IOException {
        try (ServerSocket socket = new ServerSocket(0)) {
            return socket.getLocalPort();
        }
    }

    /** Every running emulator describes itself in a pid_NNN.ini file. Returns null if none matches. */
    private static EmulatorProcess findRunning(VirtualDevice device, boolean startedHere) throws IOException {
        if (!Files.isDirectory(RUNNING_DIR)) {
            return null;
        }
        try (DirectoryStream<Path> files = Files.newDirectoryStream(RUNNING_DIR, "pid_*.ini")) {
            for (Path file : files) {
                String pid = file.getFileName().toString().replaceAll("\\D", "");
                ProcessHandle process = ProcessHandle.of(Long.parseLong(pid)).orElse(null);
                if (process == null) {
                    continue; // Left behind by an emulator that has already stopped.
                }
                Properties details = VirtualDevice.readProperties(file);
                if (!device.id().equals(details.getProperty("avd.id"))) {
                    continue;
                }
                if (details.getProperty("grpc.token") == null) {
                    throw new IOException(device.displayName() + " เปิดอยู่แล้วจากที่อื่น ปิดตัวนั้นก่อนแล้วเปิดใหม่");
                }
                return new EmulatorProcess(process, startedHere, details);
            }
        }
        return null;
    }

    int grpcPort() {
        return grpcPort;
    }

    String grpcToken() {
        return grpcToken;
    }

    /** Stops the emulator, unless something else started it. */
    void stop() {
        if (!startedHere) {
            return; // Intentional no-op: whoever started this emulator still owns it.
        }
        try {
            new ProcessBuilder(SDK.resolve("platform-tools/adb").toString(), "-s", adbSerial, "emu", "kill")
                    .redirectErrorStream(true)
                    .redirectOutput(ProcessBuilder.Redirect.appendTo(LOG.toFile()))
                    .start();
            process.onExit().get(STOP_TIMEOUT_SECONDS, TimeUnit.SECONDS);
        } catch (Exception e) {
            System.err.println("The emulator did not stop cleanly: " + e);
            process.destroy();
        }
    }
}
