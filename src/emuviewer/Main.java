package emuviewer;

import java.io.IOException;
import java.util.List;
import javax.swing.JOptionPane;
import javax.swing.SwingUtilities;

/** Opens an Android emulator in its own window, without Android Studio. */
public final class Main {

    static final String APP_NAME = "EmuViewer";

    public static void main(String[] args) {
        try {
            VirtualDevice device = chooseDevice(VirtualDevice.findAll());
            if (device == null) {
                System.exit(0); // The user closed the list without choosing.
            }
            EmulatorProcess emulator = EmulatorProcess.attachOrStart(device);
            ScreenFrame frame = new ScreenFrame(device.screenWidth(), device.screenHeight());
            EmulatorConnection connection = new EmulatorConnection(emulator);
            SwingUtilities.invokeLater(() -> new ViewerWindow(device, emulator, connection, frame).open());
        } catch (Exception e) {
            reportAndExit(e);
        }
    }

    /** Returns null if the user closes the list without choosing. */
    private static VirtualDevice chooseDevice(List<VirtualDevice> devices) throws IOException {
        if (devices.isEmpty()) {
            throw new IOException("ยังไม่มี emulator ในเครื่อง สร้างใน Device Manager ของ Android Studio ก่อน");
        }
        if (devices.size() == 1) {
            return devices.get(0);
        }
        return (VirtualDevice) JOptionPane.showInputDialog(
                null, "เลือก emulator ที่จะเปิด", APP_NAME,
                JOptionPane.PLAIN_MESSAGE, null, devices.toArray(), devices.get(0));
    }

    static void reportAndExit(Throwable error) {
        error.printStackTrace();
        JOptionPane.showMessageDialog(null, error.getMessage(), APP_NAME, JOptionPane.ERROR_MESSAGE);
        System.exit(1);
    }
}
