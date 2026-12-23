package local.emuviewer.emutest;

import android.content.Context;
import android.hardware.usb.UsbConstants;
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

/** A Scan button and every USB device that is plugged in. The user picks one of those this page can use. */
final class DeviceScanner extends LinearLayout {
    private final UsbManager manager;
    private final Predicate<UsbDevice> wanted;
    private final TextView summary;
    private final RadioGroup choices;
    private final List<UsbDevice> found = new ArrayList<>();

    /** @param wanted how this page recognizes a device it can use. */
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
        choices.clearCheck();
        choices.removeAllViews();
        int usable = 0;
        for (UsbDevice device : manager.getDeviceList().values()) {
            boolean fits = wanted.test(device);
            RadioButton choice = add(device, fits);
            if (!fits) {
                continue;
            }
            usable++;
            if (usable == 1) {
                choices.check(choice.getId());
            }
        }
        summary.setText(found.size() + " USB device(s) plugged in, " + usable + " usable on this page");
    }

    /** The chosen device as it is now, or null when nothing is chosen or it has been unplugged since the scan. */
    UsbDevice selected() {
        int index = choices.getCheckedRadioButtonId() - 1;
        if (index < 0 || index >= found.size()) {
            return null;
        }
        return manager.getDeviceList().get(found.get(index).getDeviceName());
    }

    private RadioButton add(UsbDevice device, boolean fits) {
        RadioButton choice = new RadioButton(getContext());
        choice.setId(found.size() + 1); // One more than the position in the list, because 0 is not a safe id.
        choice.setText(describe(device) + (fits ? "" : "\n(not for this page)"));
        choice.setEnabled(fits);
        found.add(device);
        choices.addView(choice);
        return choice;
    }

    private static String describe(UsbDevice device) {
        StringBuilder text = new StringBuilder(String.format(Locale.US, "%s  (%04x:%04x)",
                device.getProductName(), device.getVendorId(), device.getProductId()));
        text.append("\nmade by ").append(device.getManufacturerName());
        for (int i = 0; i < device.getInterfaceCount(); i++) {
            int kind = device.getInterface(i).getInterfaceClass();
            text.append("\n  interface ").append(i).append(": ").append(className(kind)).append(" (class ").append(kind).append(")");
        }
        return text.toString();
    }

    private static String className(int kind) {
        switch (kind) {
            case UsbConstants.USB_CLASS_COMM: return "serial control";
            case UsbConstants.USB_CLASS_CDC_DATA: return "serial data";
            case UsbConstants.USB_CLASS_PRINTER: return "printer";
            case UsbConstants.USB_CLASS_HID: return "keyboard, mouse or other input";
            case UsbConstants.USB_CLASS_MASS_STORAGE: return "storage";
            case UsbConstants.USB_CLASS_AUDIO: return "audio";
            case UsbConstants.USB_CLASS_VIDEO: return "camera";
            case UsbConstants.USB_CLASS_HUB: return "hub";
            default: return "other";
        }
    }
}
