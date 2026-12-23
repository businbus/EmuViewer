package local.emuviewer.emutest;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TableLayout;
import android.widget.TableRow;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** One USB device: its name and ids, then a table of what it can do. */
final class DeviceCard extends LinearLayout {
    private static final int DIVIDER = Color.argb(60, 255, 255, 255);

    DeviceCard(Context context, UsbDevice device) {
        super(context);
        setOrientation(VERTICAL);
        setPadding(0, 32, 0, 0);

        TextView name = text(device.getProductName(), Typeface.BOLD);
        name.setTextSize(22);
        addView(name);
        addView(text(String.format(Locale.US, "Vendor ID %04x    Product ID %04x",
                device.getVendorId(), device.getProductId()), Typeface.NORMAL));
        addView(text("Made by " + device.getManufacturerName(), Typeface.NORMAL));
        addView(table(device));
    }

    private TableLayout table(UsbDevice device) {
        TableLayout table = new TableLayout(getContext());
        table.setPadding(0, 16, 0, 0);
        table.setColumnStretchable(0, true);
        table.addView(divider());
        table.addView(row(Typeface.BOLD, "Function", "Interface", "USB class"));
        table.addView(divider());
        for (Map.Entry<String, List<Integer>> function : functions(device).entrySet()) {
            StringBuilder numbers = new StringBuilder();
            StringBuilder classes = new StringBuilder();
            for (int index : function.getValue()) {
                String separator = numbers.length() == 0 ? "" : ", ";
                numbers.append(separator).append(index);
                classes.append(separator).append(device.getInterface(index).getInterfaceClass());
            }
            table.addView(row(Typeface.NORMAL, function.getKey(), numbers.toString(), classes.toString()));
            table.addView(divider());
        }
        return table;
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

    private TableRow row(int style, String... cells) {
        TableRow row = new TableRow(getContext());
        for (String cell : cells) {
            TextView view = text(cell, style);
            view.setPadding(8, 16, 40, 16);
            row.addView(view);
        }
        return row;
    }

    private View divider() {
        View line = new View(getContext());
        line.setBackgroundColor(DIVIDER);
        // A plain view without a fixed height stretches over the whole screen.
        line.setLayoutParams(new TableLayout.LayoutParams(TableLayout.LayoutParams.MATCH_PARENT, 2));
        return line;
    }

    private TextView text(String value, int style) {
        TextView view = new TextView(getContext());
        view.setText(value);
        view.setTypeface(null, style);
        view.setTextIsSelectable(true);
        return view;
    }
}
