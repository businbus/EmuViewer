package local.emuviewer.emutest;

import android.app.Activity;
import android.hardware.usb.UsbDevice;
import android.view.KeyEvent;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import com.hoho.android.usbserial.driver.UsbSerialDriver;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Find an Arduino by its vendor id, connect to it, then send and receive lines. */
final class SerialPage extends UsbPage implements SerialLink.Listener {
    private static final int ARDUINO_VENDOR_ID = 0x2341;
    private static final int BAUD_RATE = 115200;

    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private final DeviceScanner scanner;
    private final EditText input;
    private SerialLink link;

    SerialPage(Activity activity) {
        super(activity, "SERIAL");
        scanner = new DeviceScanner(activity, "Looks for vendor id 2341 (Arduino)",
                device -> device.getVendorId() == ARDUINO_VENDOR_ID);
        input = new EditText(activity);
        input.setHint("Text to send");
        input.setSingleLine(true);
        input.setImeOptions(EditorInfo.IME_ACTION_SEND);
        input.setOnEditorActionListener((view, action, event) -> {
            // A hardware Enter arrives twice, pressed and released. Send on the press only.
            if (event == null || event.getAction() == KeyEvent.ACTION_DOWN) {
                sendTyped();
            }
            return true;
        });

        LinearLayout linkRow = new LinearLayout(activity);
        linkRow.addView(button("Connect", this::connect));
        linkRow.addView(button("Disconnect", this::disconnect));
        LinearLayout sendRow = new LinearLayout(activity);
        sendRow.addView(input, new LayoutParams(0, LayoutParams.WRAP_CONTENT, 1));
        sendRow.addView(button("Send", this::sendTyped));

        addView(scanner);
        addView(linkRow);
        addView(sendRow);
        addLog();
    }

    @Override
    public void onReceived(String text) {
        activity.runOnUiThread(() -> show("< " + text.trim()));
    }

    @Override
    public void onLost(String reason) {
        activity.runOnUiThread(() -> {
            link = null;
            show(reason);
            scanner.scan();
        });
    }

    @Override
    void close() {
        if (link != null) {
            link.close();
        }
        writer.shutdown();
        super.close();
    }

    private void connect() {
        if (link != null) {
            show("Already connected");
            return;
        }
        UsbDevice device = scanner.selected();
        if (device == null) {
            show("No Arduino chosen. Plug it in, then tap Scan.");
            return;
        }
        withPermission(device, () -> open(device));
    }

    private void open(UsbDevice device) {
        UsbSerialDriver driver = SerialLink.driverFor(device);
        if (driver == null) {
            show("No serial driver for this device");
            return;
        }
        try {
            link = SerialLink.open(manager, driver, BAUD_RATE, this);
            show("Connected to " + device.getProductName() + " at " + BAUD_RATE);
        } catch (IOException e) {
            show("Could not connect: " + e.getMessage());
        }
    }

    private void disconnect() {
        if (link == null) {
            show("Not connected");
            return;
        }
        link.close();
        link = null;
        show("Disconnected");
    }

    private void sendTyped() {
        if (link == null) {
            show("Not connected");
            return;
        }
        SerialLink target = link;
        String text = input.getText().toString();
        input.setText("");
        show("> " + text);
        writer.execute(() -> {
            try {
                target.send(text + "\n");
            } catch (IOException e) {
                activity.runOnUiThread(() -> show("Not sent: " + e.getMessage()));
            }
        });
    }
}
