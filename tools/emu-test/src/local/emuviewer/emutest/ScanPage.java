package local.emuviewer.emutest;

import android.content.Context;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.Collection;
import java.util.Locale;

/** Shows every USB device that is plugged in, and what each one holds. */
final class ScanPage extends LinearLayout {
    private final UsbManager manager;
    private final TextView result;

    ScanPage(Context context) {
        super(context);
        manager = context.getSystemService(UsbManager.class);
        setOrientation(VERTICAL);
        setPadding(24, 16, 24, 16);

        Button scan = new Button(context);
        scan.setText("Scan");
        scan.setOnClickListener(view -> scan());
        result = new TextView(context);
        result.setTextIsSelectable(true);

        addView(scan);
        addView(result);
        scan();
    }

    private void scan() {
        Collection<UsbDevice> devices = manager.getDeviceList().values();
        StringBuilder text = new StringBuilder(devices.size() + " USB device(s) plugged in\n");
        for (UsbDevice device : devices) {
            text.append('\n').append(describe(device));
        }
        result.setText(text);
    }

    private static String describe(UsbDevice device) {
        StringBuilder text = new StringBuilder(String.format(Locale.US, "%s  (%04x:%04x)",
                device.getProductName(), device.getVendorId(), device.getProductId()));
        text.append("\nmade by ").append(device.getManufacturerName());
        for (int i = 0; i < device.getInterfaceCount(); i++) {
            int kind = device.getInterface(i).getInterfaceClass();
            text.append("\n  interface ").append(i).append(": ").append(className(kind))
                    .append(" (class ").append(kind).append(")");
        }
        return text.append('\n').toString();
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
