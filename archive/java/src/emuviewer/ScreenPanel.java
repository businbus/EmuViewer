package emuviewer;

import java.awt.Color;
import java.awt.Dimension;
import java.awt.Graphics;
import java.awt.Graphics2D;
import java.awt.Point;
import java.awt.Rectangle;
import java.awt.RenderingHints;
import java.awt.event.KeyAdapter;
import java.awt.event.KeyEvent;
import java.awt.event.MouseAdapter;
import java.awt.event.MouseEvent;
import java.awt.event.MouseWheelEvent;
import java.util.Map;
import javax.swing.JPanel;
import javax.swing.SwingUtilities;
import javax.swing.Timer;

/** Draws the device screen and turns mouse and keyboard actions into touches and keys. */
final class ScreenPanel extends JPanel {

    private static final Map<Integer, String> SPECIAL_KEYS = Map.of(
            KeyEvent.VK_ENTER, "Enter",
            KeyEvent.VK_BACK_SPACE, "Backspace",
            KeyEvent.VK_DELETE, "Delete",
            KeyEvent.VK_TAB, "Tab",
            KeyEvent.VK_LEFT, "ArrowLeft",
            KeyEvent.VK_RIGHT, "ArrowRight",
            KeyEvent.VK_UP, "ArrowUp",
            KeyEvent.VK_DOWN, "ArrowDown",
            KeyEvent.VK_ESCAPE, "GoBack");

    private final ScreenFrame frame;
    private final EmulatorConnection connection;

    ScreenPanel(ScreenFrame frame, EmulatorConnection connection) {
        this.frame = frame;
        this.connection = connection;
        setBackground(Color.BLACK);
        setFocusable(true);
        setFocusTraversalKeysEnabled(false); // Tab goes to the device.

        FingerFromMouse mouse = new FingerFromMouse();
        addMouseListener(mouse);
        addMouseMotionListener(mouse);
        addMouseWheelListener(new FingerFromWheel());
        addKeyListener(new DeviceKeyboard());
    }

    @Override
    protected void paintComponent(Graphics graphics) {
        super.paintComponent(graphics);
        Graphics2D canvas = (Graphics2D) graphics;
        canvas.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BILINEAR);
        frame.draw(canvas, screenArea());
    }

    /** The largest area with the device's proportions, centered in the panel. */
    private Rectangle screenArea() {
        double scale = Math.min(
                (double) getWidth() / frame.width(),
                (double) getHeight() / frame.height());
        Dimension size = new Dimension(
                Math.max(1, (int) Math.round(frame.width() * scale)),
                Math.max(1, (int) Math.round(frame.height() * scale)));
        int x = (getWidth() - size.width) / 2;
        int y = (getHeight() - size.height) / 2;
        return new Rectangle(new Point(x, y), size);
    }

    private void touch(double panelX, double panelY, boolean pressed) {
        Rectangle area = screenArea();
        double x = (panelX - area.x) * frame.width() / area.width;
        double y = (panelY - area.y) * frame.height() / area.height;
        connection.touch(clamp(x, frame.width() - 1), clamp(y, frame.height() - 1), pressed);
    }

    private static int clamp(double value, int max) {
        return (int) Math.max(0, Math.min(max, value));
    }

    private final class FingerFromMouse extends MouseAdapter {
        private boolean down;

        @Override
        public void mousePressed(MouseEvent event) {
            requestFocusInWindow();
            if (!SwingUtilities.isLeftMouseButton(event) || !screenArea().contains(event.getPoint())) {
                return; // Intentional no-op: only a left click on the screen is a touch.
            }
            down = true;
            touch(event.getX(), event.getY(), true);
        }

        @Override
        public void mouseDragged(MouseEvent event) {
            if (down) {
                touch(event.getX(), event.getY(), true);
            }
        }

        @Override
        public void mouseReleased(MouseEvent event) {
            if (down) {
                down = false;
                touch(event.getX(), event.getY(), false);
            }
        }
    }

    /** A touch screen ignores wheel events, so scrolling is sent as a finger drag. */
    private final class FingerFromWheel extends MouseAdapter {
        private static final int PIXELS_PER_STEP = 40;
        private static final int LIFT_AFTER_MS = 80;

        private final Timer lift = new Timer(LIFT_AFTER_MS, event -> liftFinger());
        private boolean down;
        private double x;
        private double y;

        FingerFromWheel() {
            lift.setRepeats(false);
        }

        @Override
        public void mouseWheelMoved(MouseWheelEvent event) {
            if (!down) {
                down = true;
                x = event.getX();
                y = event.getY();
                touch(x, y, true);
            }
            double distance = event.getPreciseWheelRotation() * PIXELS_PER_STEP;
            if (event.isShiftDown()) { // macOS marks sideways scrolling with Shift.
                x -= distance;
            } else {
                y -= distance;
            }
            touch(x, y, true);
            lift.restart();

            if (!screenArea().contains(x, y)) {
                lift.stop();
                liftFinger(); // Out of room: the next step starts again from the mouse.
            }
        }

        private void liftFinger() {
            down = false;
            touch(x, y, false);
        }
    }

    private final class DeviceKeyboard extends KeyAdapter {
        @Override
        public void keyPressed(KeyEvent event) {
            String name = SPECIAL_KEYS.get(event.getKeyCode());
            if (name != null && !event.isMetaDown()) {
                connection.pressKey(name);
            }
        }

        @Override
        public void keyTyped(KeyEvent event) {
            char typed = event.getKeyChar();
            boolean printable = typed >= ' ' && typed < 0x7f; // The emulator accepts ASCII only.
            if (printable && !event.isMetaDown()) {
                connection.pressKey(String.valueOf(typed));
            }
        }
    }
}
