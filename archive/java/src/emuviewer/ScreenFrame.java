package emuviewer;

import java.awt.Graphics2D;
import java.awt.Rectangle;
import java.awt.image.BufferedImage;
import java.awt.image.DataBufferInt;
import java.nio.IntBuffer;

/** The latest picture of the device. Written by the stream, read by the window. */
final class ScreenFrame {

    private final BufferedImage image;
    private final int[] imagePixels;

    ScreenFrame(int width, int height) {
        image = new BufferedImage(width, height, BufferedImage.TYPE_INT_RGB);
        imagePixels = ((DataBufferInt) image.getRaster().getDataBuffer()).getData();
    }

    int width() {
        return image.getWidth();
    }

    int height() {
        return image.getHeight();
    }

    /** Takes pixels packed as 0xRRGGBBAA. */
    synchronized void update(IntBuffer rgbaPixels) {
        rgbaPixels.get(imagePixels);
        for (int i = 0; i < imagePixels.length; i++) {
            imagePixels[i] = imagePixels[i] >>> 8;
        }
    }

    synchronized void draw(Graphics2D graphics, Rectangle area) {
        graphics.drawImage(image, area.x, area.y, area.width, area.height, null);
    }
}
