import SwiftUI

/// The line between the device's screen and a panel on its right. Dragging it changes the panel's width.
/// The system's split views and inspector were not used: they report no ideal size, so windows open tiny.
struct PanelResizeHandle: View {
    static let widths: ClosedRange<CGFloat> = 260...640
    private static let grabWidth: CGFloat = 9

    @Binding var width: CGFloat
    @State private var widthAtStart: CGFloat?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: Self.grabWidth)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(drag)
            }
            .zIndex(1) // The grab area reaches over its neighbours, so it has to lie on top of them.
    }

    private var drag: some Gesture {
        // Global, because the handle moves while it is dragged.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let start = widthAtStart ?? width
                widthAtStart = start
                width = Self.width(from: start, draggedBy: value.translation.width)
            }
            .onEnded { _ in widthAtStart = nil }
    }

    /// The panel is on the right, so dragging left makes it wider.
    static func width(from start: CGFloat, draggedBy distance: CGFloat) -> CGFloat {
        min(max(start - distance, widths.lowerBound), widths.upperBound)
    }
}
