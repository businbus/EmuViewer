import AppKit
import Testing
@testable import EmuViewer

@MainActor
private final class RecordedInput: DeviceInput {
    private(set) var events: [String] = []

    func touch(x: Int, y: Int, pressed: Bool) {
        events.append("\(pressed ? "down" : "up") \(x),\(y)")
    }

    func pressKey(_ name: String) {
        events.append(name)
    }
}

/// Sends real AppKit events to a 400×600 view that shows an 800×1200 device.
@MainActor
struct DeviceScreenViewTests {
    private let input = RecordedInput()
    private let view: DeviceScreenView
    private let window: NSWindow

    init() throws {
        let renderer = try ScreenRenderer(width: 800, height: 1200, log: FrameLog())
        view = DeviceScreenView(renderer: renderer, input: input)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
    }

    @Test func mouseBecomesFingerInDevicePixels() throws {
        view.mouseDown(with: try mouse(.leftMouseDown, x: 100, yFromTop: 50))
        view.mouseDragged(with: try mouse(.leftMouseDragged, x: 100, yFromTop: 200))
        view.mouseUp(with: try mouse(.leftMouseUp, x: 100, yFromTop: 200))
        #expect(input.events == ["down 200,100", "down 200,400", "up 200,400"])
    }

    @Test func draggingOutsideStaysOnTheScreen() throws {
        view.mouseDragged(with: try mouse(.leftMouseDragged, x: 900, yFromTop: -20))
        #expect(input.events == ["down 799,0"])
    }

    @Test func wheelDragsFingerThenLiftsIt() async throws {
        let mouse = NSPoint(x: 200, y: 300)
        let finger = ScrollFinger { [input] point, pressed in
            input.touch(x: Int(point.x), y: Int(point.y), pressed: pressed)
        }
        finger.scroll(try wheel(lines: -1), at: mouse, inside: view.bounds)
        finger.scroll(try wheel(lines: -1), at: mouse, inside: view.bounds)
        try await Task.sleep(for: .milliseconds(300))
        #expect(input.events.first == "down 200,300")
        #expect(input.events.last?.hasPrefix("up 200,") == true)
        let lowest = input.events.compactMap { Int($0.split(separator: ",")[1]) }.min() ?? 300
        #expect(lowest < 300, "Scrolling down must move the finger up")
    }

    @Test func lettersAndDigitsAreTyped() throws {
        view.keyDown(with: try key("2", code: 19))
        view.keyDown(with: try key("A", code: 0))
        #expect(input.events == ["2", "A"])
    }

    @Test func specialKeysUseTheirNames() throws {
        view.keyDown(with: try key("\r", code: 36))
        view.keyDown(with: try key("\u{7f}", code: 51))
        view.keyDown(with: try key("\u{1b}", code: 53))
        view.keyDown(with: try key("\u{f700}", code: 126))
        #expect(input.events == ["Enter", "Backspace", "GoBack", "ArrowUp"])
    }

    @Test func thaiAndCommandKeysAreNotSent() throws {
        view.keyDown(with: try key("ก", code: 2))
        view.keyDown(with: try key("c", code: 8, modifiers: .command))
        #expect(input.events.isEmpty)
    }

    private func mouse(_ type: NSEvent.EventType, x: CGFloat, yFromTop: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: 600 - yFromTop), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func wheel(lines: Int32) throws -> NSEvent {
        let event = try #require(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0))
        return try #require(NSEvent(cgEvent: event))
    }

    private func key(_ text: String, code: UInt16, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }
}
