package local.emuviewer.prototype

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.toPainter
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyShortcut
import androidx.compose.ui.window.FrameWindowScope
import androidx.compose.ui.window.MenuBar
import androidx.compose.ui.window.MenuScope
import java.awt.BasicStroke
import java.awt.Color
import java.awt.Font
import java.awt.RenderingHints
import java.awt.image.BufferedImage

/** What the menus can do. Shared by the icon at the top right and the menu bar of every window. */
class AppCommands(
    val showDeviceList: () -> Unit,
    val quit: () -> Unit,
)

/**
 * The menu under the icon at the top right: the emulators with what can be done to each, then the app's own
 * commands. Same items as the Swift app. The prototype only reads, so starting and stopping are turned off.
 */
@Composable
fun MenuScope.TrayMenu(fleet: Fleet, commands: AppCommands) {
    fleet.problem?.let { Item(it, enabled = false, onClick = {}) }
    val running = fleet.devices.filter { fleet.isRunning(it.id) }
    val stopped = fleet.devices.filter { !fleet.isRunning(it.id) }
    if (running.isNotEmpty()) {
        Item("เปิดอยู่", enabled = false, onClick = {}) // AWT menus have no section titles, so a turned-off item stands in.
        running.forEach { device ->
            Menu(device.displayName) {
                Item("ดูหน้าจอ", onClick = { fleet.showScreen(device.id) })
                Item("ดู Logcat", enabled = false, onClick = {})
                Item("ปิดเครื่อง", enabled = false, onClick = {})
            }
        }
    }
    if (stopped.isNotEmpty()) {
        Item("ปิดอยู่", enabled = false, onClick = {})
        stopped.forEach { device ->
            Menu(device.displayName) {
                Item("เปิดพร้อมหน้าต่าง", enabled = false, onClick = {})
                Item("เปิดแบบไม่มีหน้าต่าง", enabled = false, onClick = {})
            }
        }
    }
    Separator()
    Item("จัดการอุปกรณ์…", onClick = commands.showDeviceList)
    Item("ติดตั้ง Android…", enabled = false, onClick = {})
    CheckboxItem("เปิดพร้อมเครื่อง", checked = false, enabled = false, onCheckedChange = {})
    Separator()
    // No Cmd+Q here: AWT's tray menu throws on any shortcut. The Mac's own app menu already has Quit with Cmd+Q.
    Item("ออกจาก EmuViewer", onClick = commands.quit)
}

/** The menus at the top of the Mac screen while one of the app's windows is in front. */
@Composable
fun FrameWindowScope.AppMenuBar(commands: AppCommands, closeWindow: () -> Unit) {
    MenuBar {
        Menu("อุปกรณ์") {
            Item("จัดการอุปกรณ์…", onClick = commands.showDeviceList, shortcut = KeyShortcut(Key.One, meta = true))
        }
        Menu("หน้าต่าง") {
            Item("ปิดหน้าต่าง", onClick = closeWindow, shortcut = KeyShortcut(Key.W, meta = true))
        }
    }
}

/**
 * The icon at the top right: a phone, with the number of running emulators inside it. AWT cannot put text next to
 * the icon like SwiftUI does, so the number is drawn into the picture. Drawn in black only: with
 * apple.awt.enableTemplateImages the Mac recolours it for a light or dark menu bar.
 */
object TrayIconPicture {
    private const val SIZE = 44 // Pixels: 22 points on a Retina screen.

    fun make(runningCount: Int): Painter {
        val image = BufferedImage(SIZE, SIZE, BufferedImage.TYPE_INT_ARGB)
        val pen = image.createGraphics()
        pen.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON)
        pen.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING, RenderingHints.VALUE_TEXT_ANTIALIAS_ON)
        pen.color = Color.BLACK
        pen.stroke = BasicStroke(3f)
        pen.drawRoundRect(10, 3, 24, 38, 8, 8)
        if (runningCount > 0) {
            drawNumber(pen, runningCount.toString())
        }
        pen.dispose()
        return image.toPainter()
    }

    private fun drawNumber(pen: java.awt.Graphics2D, number: String) {
        pen.font = Font(Font.SANS_SERIF, Font.BOLD, if (number.length > 1) 16 else 22)
        val metrics = pen.fontMetrics
        val x = (SIZE - metrics.stringWidth(number)) / 2
        val y = (SIZE - metrics.height) / 2 + metrics.ascent
        pen.drawString(number, x, y)
    }
}
