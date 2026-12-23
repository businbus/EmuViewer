import AppKit
import SwiftUI

/// Puts the device's screen in a SwiftUI window.
struct DeviceScreen: NSViewRepresentable {
    let renderer: ScreenRenderer
    let input: DeviceInput
    var rotation = ScreenRotation.none

    func makeNSView(context: Context) -> DeviceScreenView {
        DeviceScreenView(renderer: renderer, input: input)
    }

    func updateNSView(_ view: DeviceScreenView, context: Context) {
        view.rotation = rotation // The renderer updates the picture by itself.
    }
}

/// Shows the device screen and turns mouse and keyboard actions into touches and keys.
/// The window keeps this view in the device's proportions, so the picture always fills it.
final class DeviceScreenView: NSView {
    private static let specialKeys: [UInt16: String] = [ // By the key's place on a Mac keyboard.
        36: "Enter", 76: "Enter", // 76 is on the number pad.
        51: "Backspace",
        117: "Delete",
        48: "Tab",
        123: "ArrowLeft",
        124: "ArrowRight",
        125: "ArrowDown",
        126: "ArrowUp",
        53: "GoBack", // Esc
    ]

    private let renderer: ScreenRenderer
    private let input: DeviceInput
    var rotation = ScreenRotation.none {
        didSet {
            if rotation != oldValue {
                renderer.turn(to: rotation)
            }
        }
    }
    private lazy var scrollFinger = ScrollFinger { [weak self] point, pressed in
        self?.touch(point, pressed: pressed)
    }

    init(renderer: ScreenRenderer, input: DeviceInput) {
        self.renderer = renderer
        self.input = input
        super.init(frame: .zero)
        layer = renderer.layer
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self) // Typing goes to the device right away.
    }

    override func layout() {
        super.layout()
        updatePictureSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updatePictureSize() // Moved to a display with another pixel density.
    }

    private func updatePictureSize() {
        let scale = window?.backingScaleFactor ?? 1
        renderer.layer.contentsScale = scale
        renderer.layer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        renderer.redraw()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        touch(location(of: event), pressed: true)
    }

    override func mouseDragged(with event: NSEvent) {
        touch(location(of: event), pressed: true)
    }

    override func mouseUp(with event: NSEvent) {
        touch(location(of: event), pressed: false)
    }

    override func scrollWheel(with event: NSEvent) {
        scrollFinger.scroll(event, at: location(of: event), inside: bounds)
    }

    override func keyDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.command) else {
            super.keyDown(with: event)
            return
        }
        if let name = Self.specialKeys[event.keyCode] {
            input.pressKey(name)
            return
        }
        for typed in event.characters ?? "" where Self.canType(typed) {
            input.pressKey(String(typed))
        }
    }

    /// The emulator accepts printable ASCII only.
    private static func canType(_ character: Character) -> Bool {
        guard let code = character.asciiValue else {
            return false
        }
        return code >= 0x20 && code < 0x7f
    }

    private func location(of event: NSEvent) -> NSPoint {
        convert(event.locationInWindow, from: nil)
    }

    /// Takes a point in this view and touches the same place on the device.
    private func touch(_ point: NSPoint, pressed: Bool) {
        guard bounds.width > 0, bounds.height > 0 else {
            return // Intentional no-op: there is no screen to touch yet.
        }
        let inWindow = CGPoint(x: point.x / bounds.width, y: point.y / bounds.height)
        let inPicture = rotation.picturePoint(under: inWindow)
        let x = inPicture.x * CGFloat(renderer.pictureWidth)
        let y = inPicture.y * CGFloat(renderer.pictureHeight)
        input.touch(
            x: min(max(Int(x), 0), renderer.pictureWidth - 1),
            y: min(max(Int(y), 0), renderer.pictureHeight - 1),
            pressed: pressed)
    }
}
