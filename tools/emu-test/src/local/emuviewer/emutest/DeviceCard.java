package local.emuviewer.emutest;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.view.View;
import android.widget.TableLayout;
import android.widget.TableRow;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** One USB device as a table: a name on the left of each row, its value on the right. */
final class DeviceCard extends TableLayout {
    private static final int DIVIDER = Color.argb(60, 255, 255, 255);

    DeviceCard(Context context, UsbDevice device) {
        super(context);
        setPadding(0, 32, 0, 0);
        setColumnStretchable(1, true);
        addView(divider());
        addRow("Device", device.getProductName());
        addRow("Vendor ID", String.format(Locale.US, "%04x", device.getVendorId()));
        addRow("Product ID", String.format(Locale.US, "%04x", device.getProductId()));
        addRow("Made by", device.getManufacturerName());
        for (Map.Entry<String, List<Integer>> function : functions(device).entrySet()) {
            addRow(function.getKey(), interfaces(device, function.getValue()));
        }
    }

    /** For example "interface 0, 1 (class 2, 10)". */
    private static String interfaces(UsbDevice device, List<Integer> indexes) {
        StringBuilder numbers = new StringBuilder();
        StringBuilder classes = new StringBuilder();
        for (int index : indexes) {
            String separator = numbers.length() == 0 ? "" : ", ";
            numbers.append(separator).append(index);
            classes.append(separator).append(device.getInterface(index).getInterfaceClass());
        }
        return "interface " + numbers + " (class " + classes + ")";
    }

    /** The interface numbers of each function. A serial port is made of two interfaces, so they share a row. */
    private static Map<String, List<Integer>> functions(UsbDevice device) {
        Map<String, List<Integer>> functions = new LinkedHashMap<>();
        for (int i = 0; i < device.getInterfaceCount(); i++) {
            String name = functionName(device.getInterface(i).getInterfaceClass());
            functions.computeIfAbsent(name, key -> new ArrayList<>()).add(i);
        }
        return functions;
    }

    private static String functionName(int usbClass) {
        switch (usbClass) {
            case UsbConstants.USB_CLASS_COMM:
            case UsbConstants.USB_CLASS_CDC_DATA: return "Serial port";
            case UsbConstants.USB_CLASS_PRINTER: return "Printer";
            case UsbConstants.USB_CLASS_HID: return "Input device";
            case UsbConstants.USB_CLASS_MASS_STORAGE: return "Storage";
            case UsbConstants.USB_CLASS_AUDIO: return "Audio";
            case UsbConstants.USB_CLASS_VIDEO: return "Camera";
            case UsbConstants.USB_CLASS_HUB: return "Hub";
            default: return "Other";
        }
    }

    private void addRow(String name, String value) {
        TableRow row = new TableRow(getContext());
        row.addView(cell(name, Typeface.BOLD));
        row.addView(cell(value, Typeface.NORMAL));
        addView(row);
        addView(divider());
    }

    private TextView cell(String value, int style) {
        TextView view = new TextView(getContext());
        view.setText(value);
        view.setTypeface(null, style);
        view.setTextIsSelectable(true);
        view.setPadding(8, 16, 48, 16);
        return view;
    }

    private View divider() {
        View line = new View(getContext());
        line.setBackgroundColor(DIVIDER);
        // A plain view without a fixed height stretches over the whole screen.
        line.setLayoutParams(new TableLayout.LayoutParams(TableLayout.LayoutParams.MATCH_PARENT, 2));
        return line;
    }
}
