package local.emuviewer.prototype

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.jetbrains.skia.ColorAlphaType
import org.jetbrains.skia.ColorType
import org.jetbrains.skia.Image
import org.jetbrains.skia.ImageInfo
import java.nio.ByteBuffer

/** One picture from the emulator, ready to draw. */
class ScreenPicture(val image: Image, val number: Long, val receivedAt: Double)

/**
 * Turns the pixels the emulator wrote into pictures for the window. Pictures arrive on a gRPC thread; the window
 * reads [latest] while drawing, so Compose redraws the screen whenever a new picture is set.
 */
class ScreenFrames(val width: Int, val height: Int, private val log: FrameLog) {
    private val info = ImageInfo(width, height, ColorType.RGBA_8888, ColorAlphaType.OPAQUE)
    private val rowBytes = width * BYTES_PER_PIXEL
    private val recent = ArrayDeque<Image>()
    private var receivedCount = 0L
    private var lastDrawnNumber = 0L // Only touched while drawing, on the window's thread.

    var latest: ScreenPicture? by mutableStateOf(null)
        private set

    val pictureSize: Int get() = rowBytes * height

    /** Copies the picture before returning, so the emulator can write the next one. */
    @Synchronized
    fun receive(pixels: ByteBuffer) {
        val receivedAt = FrameLog.now()
        log.frameReceived(receivedAt)
        val bytes = ByteArray(pictureSize)
        pixels.get(0, bytes)
        val image = Image.makeRaster(info, bytes, rowBytes)
        receivedCount += 1
        latest = ScreenPicture(image, receivedCount, receivedAt)
        retireOldPictures(image)
    }

    /** Called by the window each time it draws, which also happens on resizing: only a new picture counts as a frame. */
    fun drawn(picture: ScreenPicture) {
        if (picture.number == lastDrawnNumber) {
            return // Intentional no-op: the same picture drawn again, so not a new frame.
        }
        lastDrawnNumber = picture.number
        log.frameShown(FrameLog.now(), picture.receivedAt)
    }

    /** Frees pictures that are long gone from the screen. A few are kept, because the window may still be drawing one. */
    private fun retireOldPictures(newest: Image) {
        recent.addLast(newest)
        while (recent.size > PICTURES_KEPT) {
            recent.removeFirst().close()
        }
    }

    private companion object {
        const val BYTES_PER_PIXEL = 4
        const val PICTURES_KEPT = 4
    }
}
