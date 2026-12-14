package local.emuviewer.serialtest;

import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbManager;
import com.hoho.android.usbserial.driver.UsbSerialDriver;
import com.hoho.android.usbserial.driver.UsbSerialPort;
import com.hoho.android.usbserial.driver.UsbSerialProber;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;

/** One open USB serial port. It reads on its own thread and tells the listener what happens. */
final class SerialLink {
    interface Listener {
        void onReceived(String text);

        void onLost(String reason);
    }

    private static final int TIMEOUT_MILLIS = 500;

    private final UsbSerialPort port;
    private final Listener listener;
    private volatile boolean closed;

    private SerialLink(UsbSerialPort port, Listener listener) {
        this.port = port;
        this.listener = listener;
    }

    /** The first serial device that is plugged in, or null when there is none. */
    static UsbSerialDriver findDriver(UsbManager manager) {
        List<UsbSerialDriver> drivers = UsbSerialProber.getDefaultProber().findAllDrivers(manager);
        if (drivers.isEmpty()) {
            return null;
        }
        return drivers.get(0);
    }

    static SerialLink open(UsbManager manager, UsbSerialDriver driver, int baudRate, Listener listener)
            throws IOException {
        UsbDeviceConnection connection = manager.openDevice(driver.getDevice());
        if (connection == null) {
            throw new IOException("Android would not open the device");
        }
        UsbSerialPort port = driver.getPorts().get(0);
        port.open(connection);
        port.setParameters(baudRate, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE);
        port.setDTR(true);

        SerialLink link = new SerialLink(port, listener);
        new Thread(link::readUntilClosed).start();
        return link;
    }

    void send(String text) throws IOException {
        port.write(text.getBytes(StandardCharsets.UTF_8), TIMEOUT_MILLIS * 4);
    }

    void close() {
        closed = true;
        try {
            port.close();
        } catch (IOException e) {
            listener.onLost("Closing the port failed: " + e.getMessage());
        }
    }

    private void readUntilClosed() {
        byte[] buffer = new byte[512];
        while (!closed) {
            try {
                int length = port.read(buffer, TIMEOUT_MILLIS);
                if (length > 0) {
                    listener.onReceived(new String(buffer, 0, length, StandardCharsets.UTF_8));
                }
            } catch (IOException e) {
                if (closed) {
                    break;
                }
                close();
                listener.onLost("Disconnected: " + e.getMessage());
            }
        }
    }
}
