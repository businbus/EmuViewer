package local.emuviewer.emutest;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TabHost;
import android.widget.TabWidget;

/** Three tabs: what is plugged in, a USB serial port, and a USB receipt printer. */
public class MainActivity extends Activity {
    private SerialPage serial;
    private PrinterPage printer;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        serial = new SerialPage(this);
        printer = new PrinterPage(this);
        setContentView(buildTabs());
    }

    @Override
    protected void onDestroy() {
        serial.close();
        printer.close();
        super.onDestroy();
    }

    /** A long device list scrolls with the rest of the page. */
    private View scrolling(View page) {
        ScrollView scroller = new ScrollView(this);
        scroller.setFillViewport(true);
        scroller.addView(page);
        return scroller;
    }

    private View buildTabs() {
        TabWidget tabs = new TabWidget(this);
        tabs.setId(android.R.id.tabs);
        FrameLayout pages = new FrameLayout(this);
        pages.setId(android.R.id.tabcontent);

        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.addView(tabs);
        column.addView(pages, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));

        TabHost host = new TabHost(this, null);
        host.addView(column);
        host.setup();
        host.addTab(host.newTabSpec("scan").setIndicator("Scan").setContent(tag -> scrolling(new ScanPage(this))));
        host.addTab(host.newTabSpec("arduino").setIndicator("Arduino").setContent(tag -> scrolling(serial)));
        host.addTab(host.newTabSpec("printer").setIndicator("Printer").setContent(tag -> scrolling(printer)));
        return host;
    }
}
