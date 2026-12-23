package local.emuviewer.emutest;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** What the two pages share: a log at the bottom and asking Android for permission to use a device. */
abstract class UsbPage extends LinearLayout {
    final Activity activity;
    final UsbManager manager;
    private final String permissionAction;
    private final BroadcastReceiver permissionAnswer;
    private final TextView history;
    private final ScrollView scroller;
    private Runnable afterPermission;

    UsbPage(Activity activity, String name) {
        super(activity);
        this.activity = activity;
        this.manager = activity.getSystemService(UsbManager.class);
        this.permissionAction = activity.getPackageName() + ".PERMISSION_" + name;
        this.history = new TextView(activity);
        this.scroller = new ScrollView(activity);
        this.permissionAnswer = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                if (!intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                    show("Permission denied");
                    return;
                }
                afterPermission.run();
            }
        };
        setOrientation(VERTICAL);
        setPadding(24, 16, 24, 16);
        history.setTextIsSelectable(true);
        scroller.addView(history);
        activity.registerReceiver(permissionAnswer, new IntentFilter(permissionAction));
    }

    /** Puts the log under everything the page has added so far. */
    final void addLog() {
        addView(button("Clear log", () -> history.setText("")));
        addView(scroller, new LayoutParams(LayoutParams.MATCH_PARENT, 0, 1));
    }

    /** Runs the action now if the device may be used, otherwise after the user allows it. */
    final void withPermission(UsbDevice device, Runnable action) {
        if (manager.hasPermission(device)) {
            action.run();
            return;
        }
        afterPermission = action;
        Intent answer = new Intent(permissionAction).setPackage(activity.getPackageName());
        manager.requestPermission(device, PendingIntent.getBroadcast(activity, 0, answer, 0));
    }

    final Button button(String text, Runnable action) {
        Button button = new Button(activity);
        button.setText(text);
        button.setOnClickListener(view -> action.run());
        return button;
    }

    final void show(String line) {
        history.append(line + "\n");
        scroller.post(() -> scroller.fullScroll(View.FOCUS_DOWN));
    }

    void close() {
        activity.unregisterReceiver(permissionAnswer);
    }
}
