package local.emuviewer.prototype

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.utf16CodePoint
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.IntSize
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Rect
import org.jetbrains.skia.SamplingMode

/** What the window shows: the device screen once pictures arrive, a spinner before, a message if it ended. */
@Composable
fun DeviceWindowContent(frames: ScreenFrames, input: DeviceInput?, problem: String?) {
    MaterialTheme {
        Surface(modifier = Modifier.fillMaxSize()) {
            Box(contentAlignment = Alignment.Center) {
                when {
                    problem != null -> Text(problem, style = MaterialTheme.typography.bodyLarge)
                    frames.latest == null -> CircularProgressIndicator()
                    else -> DeviceScreen(frames, input)
                }
            }
        }
    }
}

/** The emulator's picture, kept at the device's shape. Clicks become touches and typing becomes key presses. */
@Composable
private fun DeviceScreen(frames: ScreenFrames, input: DeviceInput?) {
    val focus = remember { FocusRequester() }
    val paint = remember { Paint() }
    val touches = remember(input) { input?.let { TouchTranslator(it, frames.width, frames.height) } }
    LaunchedEffect(Unit) { focus.requestFocus() }

    Canvas(
        modifier = Modifier
            .aspectRatio(frames.width.toFloat() / frames.height)
            .focusRequester(focus)
            .focusable()
            .onKeyEvent { event -> input?.let { KeyTranslator.send(event, it) } ?: false }
            .pointerInput(touches) {
                if (touches == null) {
                    return@pointerInput // Intentional no-op: a snapshot has nothing to send touches to.
                }
                awaitPointerEventScope {
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.first()
                        touches.handle(event.type, change.position, change.pressed, size)
                    }
                }
            },
    ) {
        val picture = frames.latest ?: return@Canvas // Intentional no-op: the spinner shows until a picture arrives.
        val from = Rect.makeWH(frames.width.toFloat(), frames.height.toFloat())
        val to = Rect.makeWH(size.width, size.height)
        drawIntoCanvas { canvas ->
            canvas.nativeCanvas.drawImageRect(picture.image, from, to, SamplingMode.LINEAR, paint, true)
        }
        frames.drawn(picture)
    }
}

/** Takes a point in the window and touches the same place on the device. */
private class TouchTranslator(private val input: DeviceInput, private val width: Int, private val height: Int) {
    fun handle(type: PointerEventType, position: Offset, pressed: Boolean, area: IntSize) {
        if (area.width == 0 || area.height == 0) {
            return // Intentional no-op: there is no screen to touch yet.
        }
        val x = (position.x / area.width * width).toInt().coerceIn(0, width - 1)
        val y = (position.y / area.height * height).toInt().coerceIn(0, height - 1)
        when (type) {
            PointerEventType.Press -> input.touch(x, y, pressed = true)
            PointerEventType.Move -> if (pressed) input.touch(x, y, pressed = true)
            PointerEventType.Release -> input.touch(x, y, pressed = false)
            else -> Unit // Enter, Exit and scrolling are not touches.
        }
    }
}

/** Sends Mac key presses to the device, by the same rules as the Swift app. */
private object KeyTranslator {
    private val specialKeys = mapOf(
        Key.Enter to "Enter",
        Key.NumPadEnter to "Enter",
        Key.Backspace to "Backspace",
        Key.Delete to "Delete",
        Key.Tab to "Tab",
        Key.DirectionLeft to "ArrowLeft",
        Key.DirectionRight to "ArrowRight",
        Key.DirectionDown to "ArrowDown",
        Key.DirectionUp to "ArrowUp",
        Key.Escape to "GoBack",
    )
    private val typeable = 0x20 until 0x7f // The emulator accepts printable ASCII only.

    /** Returns true if the key went to the device, so the window does not handle it too. */
    fun send(event: KeyEvent, input: DeviceInput): Boolean {
        if (event.type != KeyEventType.KeyDown || event.isMetaPressed) {
            return false // Cmd shortcuts stay with the app.
        }
        val special = specialKeys[event.key]
        if (special != null) {
            input.pressKey(special)
            return true
        }
        if (event.utf16CodePoint !in typeable) {
            return false
        }
        input.pressKey(event.utf16CodePoint.toChar().toString())
        return true
    }
}
