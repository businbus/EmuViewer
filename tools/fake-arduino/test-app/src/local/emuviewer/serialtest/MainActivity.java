package local.emuviewer.serialtest;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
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

/** A screen for trying a USB serial device: what arrives is listed, what you type is sent. */
public class MainActivity extends Activity implements SerialLink.Listener {
    private static final String ACTION_PERMISSION = "local.emuviewer.serialtest.PERMISSION";
    private static final int BAUD_RATE = 115200;

    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private final BroadcastReceiver permissionAnswer = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (!intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                show("Permission denied");
                return;
            }
            connect();
        }
    };

    private UsbManager manager;
    private SerialLink link;
    private TextView history;
    private ScrollView scroller;
    private EditText input;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        manager = getSystemService(UsbManager.class);
        setContentView(buildScreen());
        input.requestFocus(); // Typing on the Mac keyboard works without tapping the field first.
        registerReceiver(permissionAnswer, new IntentFilter(ACTION_PERMISSION));
        connect();
    }

    @Override
    protected void onDestroy() {
        unregisterReceiver(permissionAnswer);
        if (link != null) {
            link.close();
        }
        writer.shutdown();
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
        Button connectButton = new Button(this);
        connectButton.setText("Connect");
        connectButton.setOnClickListener(view -> connect());

        history = new TextView(this);
        history.setTextIsSelectable(true);
        scroller = new ScrollView(this);
        scroller.addView(history);

        input = new EditText(this);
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

        Button sendButton = new Button(this);
        sendButton.setText("Send");
        sendButton.setOnClickListener(view -> sendTyped());

        LinearLayout sendRow = new LinearLayout(this);
        sendRow.addView(input, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
        sendRow.addView(sendButton);

        LinearLayout screen = new LinearLayout(this);
        screen.setOrientation(LinearLayout.VERTICAL);
        screen.addView(connectButton);
        screen.addView(scroller, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        screen.addView(sendRow);
        return screen;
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
            Intent answer = new Intent(ACTION_PERMISSION).setPackage(getPackageName());
            manager.requestPermission(driver.getDevice(), PendingIntent.getBroadcast(this, 0, answer, 0));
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
        String text = input.getText().toString();
        input.setText("");
        show("> " + text);
        writer.execute(() -> {
            try {
                target.send(text + "\n");
            } catch (IOException e) {
                runOnUiThread(() -> show("Not sent: " + e.getMessage()));
            }
        });
    }

    private void show(String line) {
        history.append(line + "\n");
        scroller.post(() -> scroller.fullScroll(View.FOCUS_DOWN));
    }
}
