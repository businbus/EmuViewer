import AppKit

/// A touch screen ignores wheel events, so scrolling is sent as a finger drag.
@MainActor
final class ScrollFinger {
    private static let pointsPerWheelStep: CGFloat = 40
    private static let liftDelay = DispatchTimeInterval.milliseconds(80)

    private let touch: (NSPoint, _ pressed: Bool) -> Void
    private var position: NSPoint? // Nil while the finger is up.
    private var lifting: DispatchWorkItem?

    init(touch: @escaping (NSPoint, _ pressed: Bool) -> Void) {
        self.touch = touch
    }

    func scroll(_ event: NSEvent, at mouse: NSPoint, inside area: NSRect) {
        guard event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 else {
            return // Intentional no-op: a trackpad also reports the start and end of a gesture.
        }
        var finger = position ?? mouse
        if position == nil {
            touch(finger, true)
        }
        let pointsPerUnit = event.hasPreciseScrollingDeltas ? 1 : Self.pointsPerWheelStep
        finger.x += event.scrollingDeltaX * pointsPerUnit
        finger.y += event.scrollingDeltaY * pointsPerUnit
        touch(finger, true)
        position = finger

        if area.contains(finger) {
            liftSoon()
        } else {
            lift() // Out of room: the next step starts again from the mouse.
        }
    }

    private func liftSoon() {
        lifting?.cancel()
        let lifting = DispatchWorkItem { [weak self] in self?.lift() }
        self.lifting = lifting
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.liftDelay, execute: lifting)
    }

    private func lift() {
        lifting?.cancel()
        guard let finger = position else {
            return // Intentional no-op: already up.
        }
        position = nil
        touch(finger, false)
    }
}
