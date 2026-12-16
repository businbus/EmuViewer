package local.emuviewer.printtest;

import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** A USB receipt printer that understands ESC/POS. */
final class UsbPrinter {
    private static final int TIMEOUT_MILLIS = 5000;
    private static final byte[] RESET = {0x1b, '@'};
    private static final byte[] FEED_AND_CUT = {'\n', '\n', '\n', 0x1d, 'V', 1};

    final UsbDevice device;
    private final UsbInterface printerInterface;

    private UsbPrinter(UsbDevice device, UsbInterface printerInterface) {
        this.device = device;
        this.printerInterface = printerInterface;
    }

    /** The first printer that is plugged in, or null when there is none. */
    static UsbPrinter find(UsbManager manager) {
        for (UsbDevice device : manager.getDeviceList().values()) {
            for (int i = 0; i < device.getInterfaceCount(); i++) {
                UsbInterface candidate = device.getInterface(i);
                if (candidate.getInterfaceClass() == UsbConstants.USB_CLASS_PRINTER) {
                    return new UsbPrinter(device, candidate);
                }
            }
        }
        return null;
    }

    /** Prints the text, feeds the paper and cuts it. Returns how many bytes were sent. */
    int print(UsbManager manager, String text) throws IOException {
        ByteArrayOutputStream job = new ByteArrayOutputStream();
        job.write(RESET);
        job.write(text.getBytes(StandardCharsets.US_ASCII));
        job.write(FEED_AND_CUT);
        byte[] bytes = job.toByteArray();

        UsbEndpoint output = output();
        UsbDeviceConnection connection = manager.openDevice(device);
        if (connection == null) {
            throw new IOException("Android would not open the printer");
        }
        try {
            if (!connection.claimInterface(printerInterface, true)) {
                throw new IOException("Another app is using the printer");
            }
            int sent = connection.bulkTransfer(output, bytes, bytes.length, TIMEOUT_MILLIS);
            if (sent != bytes.length) {
                throw new IOException("Sent " + sent + " of " + bytes.length + " bytes");
            }
            return sent;
        } finally {
            connection.releaseInterface(printerInterface);
            connection.close();
        }
    }

    private UsbEndpoint output() throws IOException {
        for (int i = 0; i < printerInterface.getEndpointCount(); i++) {
            UsbEndpoint endpoint = printerInterface.getEndpoint(i);
            if (endpoint.getDirection() == UsbConstants.USB_DIR_OUT) {
                return endpoint;
            }
        }
        throw new IOException("The printer has no output");
    }
}
