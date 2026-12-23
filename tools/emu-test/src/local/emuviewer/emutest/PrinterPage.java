package local.emuviewer.emutest;

import android.app.Activity;
import android.graphics.Typeface;
import android.hardware.usb.UsbDevice;
import android.widget.EditText;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Find a printer by its interface class, then print the text on it. */
final class PrinterPage extends UsbPage {
    private final ExecutorService printing = Executors.newSingleThreadExecutor();
    private final DeviceScanner scanner;
    private final EditText receipt;

    PrinterPage(Activity activity) {
        super(activity, "PRINTER");
        scanner = new DeviceScanner(activity, "Looks for a USB printer interface (class 7)",
                device -> UsbPrinter.on(device) != null);
        receipt = new EditText(activity);
        receipt.setText("EmuViewer print test\n1 x Coffee          55.00\nTOTAL               55.00");
        receipt.setTypeface(Typeface.MONOSPACE);

        addView(scanner);
        addView(receipt);
        addView(button("Print", this::print));
        addLog();
    }

    @Override
    void close() {
        printing.shutdown();
        super.close();
    }

    private void print() {
        UsbDevice device = scanner.selected();
        if (device == null) {
            show("No printer chosen. Plug it in, then tap Scan.");
            return;
        }
        withPermission(device, () -> send(UsbPrinter.on(device)));
    }

    private void send(UsbPrinter printer) {
        String text = receipt.getText().toString();
        printing.execute(() -> {
            try {
                int sent = printer.print(manager, text);
                activity.runOnUiThread(() -> show("Printed: " + sent + " bytes"));
            } catch (IOException e) {
                activity.runOnUiThread(() -> show("Not printed: " + e.getMessage()));
            }
        });
    }
}
