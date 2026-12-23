package local.emuviewer.emutest;

import android.content.Context;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.Collection;

/** Shows every USB device that is plugged in, and what each one holds. */
final class ScanPage extends LinearLayout {
    private final UsbManager manager;
    private final TextView summary;
    private final LinearLayout cards;

    ScanPage(Context context) {
        super(context);
        manager = context.getSystemService(UsbManager.class);
        setOrientation(VERTICAL);
        setPadding(24, 16, 24, 16);

        Button scan = new Button(context);
        scan.setText("Scan");
        scan.setOnClickListener(view -> scan());
        summary = new TextView(context);
        cards = new LinearLayout(context);
        cards.setOrientation(VERTICAL);

        addView(scan);
        addView(summary);
        addView(cards);
        scan();
    }

    private void scan() {
        Collection<UsbDevice> devices = manager.getDeviceList().values();
        summary.setText(devices.size() + " USB device(s) plugged in");
        cards.removeAllViews();
        for (UsbDevice device : devices) {
            cards.addView(new DeviceCard(getContext(), device));
        }
    }
}
