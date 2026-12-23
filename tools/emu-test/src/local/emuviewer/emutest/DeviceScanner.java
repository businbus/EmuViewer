package local.emuviewer.emutest;

import android.content.Context;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.function.Predicate;

/** A Scan button and the USB devices it found that fit one page. The user picks one of them. */
final class DeviceScanner extends LinearLayout {
    private final UsbManager manager;
    private final Predicate<UsbDevice> wanted;
    private final TextView summary;
    private final RadioGroup choices;
    private final List<UsbDevice> found = new ArrayList<>();

    /** @param wanted how this page recognizes its device. */
    DeviceScanner(Context context, String rule, Predicate<UsbDevice> wanted) {
        super(context);
        this.manager = context.getSystemService(UsbManager.class);
        this.wanted = wanted;
        setOrientation(VERTICAL);

        Button scan = new Button(context);
        scan.setText("Scan");
        scan.setOnClickListener(view -> scan());

        TextView explanation = new TextView(context);
        explanation.setText(rule);
        summary = new TextView(context);
        choices = new RadioGroup(context);

        addView(explanation);
        addView(scan);
        addView(summary);
        addView(choices);
        scan();
    }

    void scan() {
        found.clear();
        choices.removeAllViews();
        for (UsbDevice device : manager.getDeviceList().values()) {
            if (wanted.test(device)) {
                add(device);
            }
        }
        int all = manager.getDeviceList().size();
        summary.setText("Found " + found.size() + " of " + all + " USB device(s)");
        if (!found.isEmpty()) {
            choices.check(0);
        }
    }

    /** The chosen device as it is now, or null when nothing is chosen or it has been unplugged since the scan. */
    UsbDevice selected() {
        int index = choices.getCheckedRadioButtonId();
        if (index < 0 || index >= found.size()) {
            return null;
        }
        return manager.getDeviceList().get(found.get(index).getDeviceName());
    }

    private void add(UsbDevice device) {
        RadioButton choice = new RadioButton(getContext());
        choice.setId(found.size()); // The id is the position in the list.
        choice.setText(describe(device));
        found.add(device);
        choices.addView(choice);
    }

    private static String describe(UsbDevice device) {
        StringBuilder classes = new StringBuilder();
        for (int i = 0; i < device.getInterfaceCount(); i++) {
            classes.append(i == 0 ? "" : ", ").append(device.getInterface(i).getInterfaceClass());
        }
        return String.format(Locale.US, "%s  (%04x:%04x)\ninterface class: %s",
                device.getProductName(), device.getVendorId(), device.getProductId(), classes);
    }
}
