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
    private final EditText receipt;

    PrinterPage(Activity activity) {
        super(activity, "PRINTER");
        receipt = new EditText(activity);
        receipt.setText("EmuViewer print test\n1 x Coffee          55.00\nTOTAL               55.00");
        receipt.setTypeface(Typeface.MONOSPACE);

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
        UsbDevice device = findDevice(candidate -> UsbPrinter.on(candidate) != null);
        if (device == null) {
            show("No printer found (USB class 7). Plug it in, then tap Print.");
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
