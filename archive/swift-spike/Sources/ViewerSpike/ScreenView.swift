import AppKit
import SwiftUI

/// Puts the Metal layer in the window and turns the mouse into a finger.
struct ScreenView: NSViewRepresentable {
    let model: ViewerModel

    func makeNSView(context: Context) -> TouchView {
        TouchView(model: model)
    }

    func updateNSView(_ view: TouchView, context: Context) {
        // Intentional no-op: the renderer updates the layer by itself.
    }
}

final class TouchView: NSView {
    private let model: ViewerModel

    init(model: ViewerModel) {
        self.model = model
        super.init(frame: .zero)
        layer = model.renderer.layer
        wantsLayer = true
        clickIfAsked()
    }

    /// `--click-x 600 --click-y 350` clicks there once, five seconds after opening.
    private func clickIfAsked() {
        let x = UserDefaults.standard.double(forKey: "-click-x")
        let y = UserDefaults.standard.double(forKey: "-click-y")
        guard x > 0, y > 0 else {
            return // Intentional no-op: no test click was asked for.
        }
        Task {
            try await Task.sleep(for: .seconds(5))
            do {
                try clickForTest(deviceX: x, deviceY: y)
            } catch {
                print("Test click failed: \(error.localizedDescription)")
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 1
        model.renderer.layer.contentsScale = scale
        model.renderer.layer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    override func mouseDown(with event: NSEvent) {
        touch(event, pressed: true)
    }

    override func mouseDragged(with event: NSEvent) {
        touch(event, pressed: true)
    }

    override func mouseUp(with event: NSEvent) {
        touch(event, pressed: false)
    }

    /// Sends a real mouse click through the window, aimed at a point on the device's screen.
    func clickForTest(deviceX: Double, deviceY: Double) throws {
        guard let window else {
            throw SpikeError("The screen is not in a window yet")
        }
        let point = NSPoint(
            x: deviceX / Double(model.emulator.screenWidth) * bounds.width,
            y: deviceY / Double(model.emulator.screenHeight) * bounds.height)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let click = NSEvent.mouseEvent(
                with: type, location: convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw SpikeError("Could not create a mouse click")
            }
            window.sendEvent(click)
        }
    }

    private func touch(_ event: NSEvent, pressed: Bool) {
        let point = convert(event.locationInWindow, from: nil)
        let x = point.x / bounds.width * CGFloat(model.emulator.screenWidth)
        let y = point.y / bounds.height * CGFloat(model.emulator.screenHeight)
        model.connection.touch(
            x: min(max(Int(x), 0), model.emulator.screenWidth - 1),
            y: min(max(Int(y), 0), model.emulator.screenHeight - 1),
            pressed: pressed)
    }
}
