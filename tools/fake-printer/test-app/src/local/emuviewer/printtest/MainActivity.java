package local.emuviewer.printtest;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.hardware.usb.UsbManager;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** A screen for trying a USB receipt printer: type something and print it. */
public class MainActivity extends Activity {
    private static final String ACTION_PERMISSION = "local.emuviewer.printtest.PERMISSION";

    private final ExecutorService printing = Executors.newSingleThreadExecutor();
    private final BroadcastReceiver permissionAnswer = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (!intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                show("Permission denied");
                return;
            }
            print();
        }
    };

    private UsbManager manager;
    private EditText input;
    private TextView history;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        manager = getSystemService(UsbManager.class);
        setContentView(buildScreen());
        registerReceiver(permissionAnswer, new IntentFilter(ACTION_PERMISSION));
    }

    @Override
    protected void onDestroy() {
        unregisterReceiver(permissionAnswer);
        printing.shutdown();
        super.onDestroy();
    }

    private View buildScreen() {
        input = new EditText(this);
        input.setText("EmuViewer print test\n1 x Coffee          55.00\nTOTAL               55.00");
        input.setTypeface(android.graphics.Typeface.MONOSPACE);

        Button printButton = new Button(this);
        printButton.setText("Print");
        printButton.setOnClickListener(view -> print());

        history = new TextView(this);
        ScrollView scroller = new ScrollView(this);
        scroller.addView(history);

        LinearLayout screen = new LinearLayout(this);
        screen.setOrientation(LinearLayout.VERTICAL);
        screen.addView(input);
        screen.addView(printButton);
        screen.addView(scroller, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        return screen;
    }

    private void print() {
        UsbPrinter printer = UsbPrinter.find(manager);
        if (printer == null) {
            show("No USB printer. Plug it in, then tap Print.");
            return;
        }
        if (!manager.hasPermission(printer.device)) {
            Intent answer = new Intent(ACTION_PERMISSION).setPackage(getPackageName());
            manager.requestPermission(printer.device, PendingIntent.getBroadcast(this, 0, answer, 0));
            return;
        }
        String text = input.getText().toString();
        printing.execute(() -> {
            try {
                int sent = printer.print(manager, text);
                runOnUiThread(() -> show("Printed: " + sent + " bytes"));
            } catch (IOException e) {
                runOnUiThread(() -> show("Not printed: " + e.getMessage()));
            }
        });
    }

    private void show(String line) {
        history.append(line + "\n");
    }
}
