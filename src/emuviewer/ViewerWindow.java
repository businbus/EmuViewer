package emuviewer;

import java.awt.BorderLayout;
import java.awt.Desktop;
import java.awt.Dimension;
import java.awt.FlowLayout;
import java.awt.GraphicsEnvironment;
import java.awt.Rectangle;
import java.awt.desktop.QuitStrategy;
import java.awt.event.WindowAdapter;
import java.awt.event.WindowEvent;
import java.io.IOException;
import javax.swing.JButton;
import javax.swing.JFrame;
import javax.swing.JPanel;
import javax.swing.SwingUtilities;

/** The window: the device screen with Back, Home and Recent buttons below it. */
final class ViewerWindow {

    private static final double DESKTOP_SHARE = 0.88;

    private final VirtualDevice device;
    private final EmulatorProcess emulator;
    private final EmulatorConnection connection;
    private final ScreenFrame frame;
    private final ScreenPanel screen;
    private final JFrame window;
    private boolean closing;

    ViewerWindow(
            VirtualDevice device, EmulatorProcess emulator, EmulatorConnection connection, ScreenFrame frame) {
        this.device = device;
        this.emulator = emulator;
        this.connection = connection;
        this.frame = frame;
        this.screen = new ScreenPanel(frame, connection);
        this.window = new JFrame(device.displayName());
    }

    void open() {
        screen.setPreferredSize(startingSize());

        window.add(screen, BorderLayout.CENTER);
        window.add(createButtons(), BorderLayout.SOUTH);
        window.setDefaultCloseOperation(JFrame.DO_NOTHING_ON_CLOSE);
        window.addWindowListener(new WindowAdapter() {
            @Override
            public void windowClosing(WindowEvent event) {
                close();
            }
        });
        // Cmd+Q must close the window too, otherwise the hidden emulator keeps running.
        Desktop.getDesktop().setQuitStrategy(QuitStrategy.CLOSE_ALL_WINDOWS);
        window.pack();
        window.setLocationRelativeTo(null);
        window.setVisible(true);
        screen.requestFocusInWindow();

        try {
            connection.streamScreen(frame, screen::repaint, this::showLostEmulator);
        } catch (IOException e) {
            Main.reportAndExit(e);
        }
    }

    /** As large as fits on the desktop, keeping the device's proportions. */
    private Dimension startingSize() {
        Rectangle desktop = GraphicsEnvironment.getLocalGraphicsEnvironment().getMaximumWindowBounds();
        double scale = Math.min(
                desktop.width * DESKTOP_SHARE / frame.width(),
                desktop.height * DESKTOP_SHARE / frame.height());
        return new Dimension((int) (frame.width() * scale), (int) (frame.height() * scale));
    }

    private JPanel createButtons() {
        JPanel buttons = new JPanel(new FlowLayout(FlowLayout.CENTER, 12, 4));
        buttons.add(createButton("Back", "GoBack"));
        buttons.add(createButton("Home", "GoHome"));
        buttons.add(createButton("Recent", "AppSwitch"));
        return buttons;
    }

    private JButton createButton(String label, String key) {
        JButton button = new JButton(label);
        button.setFocusable(false); // Typing keeps going to the device.
        button.addActionListener(event -> connection.pressKey(key));
        return button;
    }

    private void showLostEmulator(Throwable error) {
        SwingUtilities.invokeLater(() ->
                Main.reportAndExit(new IOException("emulator ปิดไปแล้ว เปิด " + Main.APP_NAME + " ใหม่อีกครั้ง", error)));
    }

    private void close() {
        if (closing) {
            return; // Intentional no-op: already closing.
        }
        closing = true;
        window.setTitle(device.displayName() + " กำลังปิด…");
        Thread stopper = new Thread(() -> {
            connection.close();
            emulator.stop();
            System.exit(0);
        }, "emulator-stopper");
        stopper.start();
    }
}
