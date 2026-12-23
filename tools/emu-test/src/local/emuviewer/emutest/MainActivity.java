package local.emuviewer.emutest;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Typeface;
import android.hardware.usb.UsbManager;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import com.hoho.android.usbserial.driver.UsbSerialDriver;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One screen for trying both devices: talk to a USB serial port and print on a USB receipt printer. */
public class MainActivity extends Activity implements SerialLink.Listener {
    private static final String SERIAL_PERMISSION = "local.emuviewer.emutest.SERIAL_PERMISSION";
    private static final String PRINTER_PERMISSION = "local.emuviewer.emutest.PRINTER_PERMISSION";
    private static final int BAUD_RATE = 115200;

    private final ExecutorService work = Executors.newSingleThreadExecutor();
    private final BroadcastReceiver permissionAnswer = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (!intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                show("Permission denied");
                return;
            }
            if (SERIAL_PERMISSION.equals(intent.getAction())) {
                connect();
                return;
            }
            print();
        }
    };

    private UsbManager manager;
    private SerialLink link;
    private EditText serialInput;
    private EditText receiptInput;
    private TextView history;
    private ScrollView scroller;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        manager = getSystemService(UsbManager.class);
        setContentView(buildScreen());
        IntentFilter answers = new IntentFilter(SERIAL_PERMISSION);
        answers.addAction(PRINTER_PERMISSION);
        registerReceiver(permissionAnswer, answers);
    }

    @Override
    protected void onDestroy() {
        unregisterReceiver(permissionAnswer);
        if (link != null) {
            link.close();
        }
        work.shutdown();
        super.onDestroy();
    }

    @Override
    public void onReceived(String text) {
        runOnUiThread(() -> show("< " + text.trim()));
    }

    @Override
    public void onLost(String reason) {
        runOnUiThread(() -> {
            link = null;
            show(reason);
        });
    }

    private View buildScreen() {
        serialInput = new EditText(this);
        serialInput.setHint("Text to send");
        serialInput.setSingleLine(true);
        serialInput.setImeOptions(EditorInfo.IME_ACTION_SEND);
        serialInput.setOnEditorActionListener((view, action, event) -> {
            // A hardware Enter arrives twice, pressed and released. Send on the press only.
            if (event == null || event.getAction() == KeyEvent.ACTION_DOWN) {
                sendTyped();
            }
            return true;
        });

        LinearLayout sendRow = new LinearLayout(this);
        sendRow.addView(serialInput, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
        sendRow.addView(button("Send", this::sendTyped));

        receiptInput = new EditText(this);
        receiptInput.setText("EmuViewer print test\n1 x Coffee          55.00\nTOTAL               55.00");
        receiptInput.setTypeface(Typeface.MONOSPACE);

        history = new TextView(this);
        history.setTextIsSelectable(true);
        scroller = new ScrollView(this);
        scroller.addView(history);

        LinearLayout screen = new LinearLayout(this);
        screen.setOrientation(LinearLayout.VERTICAL);
        screen.setPadding(24, 16, 24, 16);
        screen.addView(heading("Arduino (serial)"));
        screen.addView(button("Connect", this::connect));
        screen.addView(sendRow);
        screen.addView(heading("Receipt printer (USB class 7)"));
        screen.addView(receiptInput);
        screen.addView(button("Print", this::print));
        screen.addView(heading("Log"));
        screen.addView(scroller, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        return screen;
    }

    private TextView heading(String text) {
        TextView heading = new TextView(this);
        heading.setText(text);
        heading.setTextSize(18);
        heading.setPadding(0, 24, 0, 8);
        return heading;
    }

    private Button button(String text, Runnable action) {
        Button button = new Button(this);
        button.setText(text);
        button.setOnClickListener(view -> action.run());
        return button;
    }

    private void connect() {
        if (link != null) {
            show("Already connected");
            return;
        }
        UsbSerialDriver driver = SerialLink.findDriver(manager);
        if (driver == null) {
            show("No USB serial device. Plug it in, then tap Connect.");
            return;
        }
        if (!manager.hasPermission(driver.getDevice())) {
            manager.requestPermission(driver.getDevice(), answerTo(SERIAL_PERMISSION));
            return;
        }
        try {
            link = SerialLink.open(manager, driver, BAUD_RATE, this);
            show("Connected to " + driver.getDevice().getProductName() + " at " + BAUD_RATE);
        } catch (IOException e) {
            show("Could not connect: " + e.getMessage());
        }
    }

    private void sendTyped() {
        if (link == null) {
            show("Not connected");
            return;
        }
        SerialLink target = link;
        String text = serialInput.getText().toString();
        serialInput.setText("");
        show("> " + text);
        work.execute(() -> {
            try {
                target.send(text + "\n");
            } catch (IOException e) {
                runOnUiThread(() -> show("Not sent: " + e.getMessage()));
            }
        });
    }

    private void print() {
        UsbPrinter printer = UsbPrinter.find(manager);
        if (printer == null) {
            show("No USB printer. Plug it in, then tap Print.");
            return;
        }
        if (!manager.hasPermission(printer.device)) {
            manager.requestPermission(printer.device, answerTo(PRINTER_PERMISSION));
            return;
        }
        String text = receiptInput.getText().toString();
        work.execute(() -> {
            try {
                int sent = printer.print(manager, text);
                runOnUiThread(() -> show("Printed: " + sent + " bytes"));
            } catch (IOException e) {
                runOnUiThread(() -> show("Not printed: " + e.getMessage()));
            }
        });
    }

    private PendingIntent answerTo(String action) {
        return PendingIntent.getBroadcast(this, 0, new Intent(action).setPackage(getPackageName()), 0);
    }

    private void show(String line) {
        history.append(line + "\n");
        scroller.post(() -> scroller.fullScroll(View.FOCUS_DOWN));
    }
}
