import QuartzCore
import SwiftUI

/// The window of one emulator: its screen with Back, Home and Recent buttons below it.
struct ViewerView: View {
    private static let desktopShare = 0.88

    let session: EmulatorSession
    let sessions: EmulatorSessions

    private var device: VirtualDevice { session.device }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(
                    minWidth: 200, idealWidth: startingSize.width, maxWidth: .infinity,
                    minHeight: 200, idealHeight: startingSize.height, maxHeight: .infinity)
            Divider()
            controls
        }
        .navigationTitle(device.displayName)
        .task {
            session.start()
            await SmoothnessTest.runIfRequested(on: session)
        }
        .onDisappear {
            Task { await sessions.close(session) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.state {
        case .starting:
            ProgressView("กำลังเปิด emulator…")
        case .viewing(let screen):
            DeviceScreen(renderer: screen.renderer, input: screen.connection)
                .aspectRatio(CGFloat(device.screenWidth) / CGFloat(device.screenHeight), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
        case .failed(let message):
            ContentUnavailableView(
                "แสดงหน้าจอไม่ได้", systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }

    private var controls: some View {
        HStack {
            button("Back", key: "GoBack")
            button("Home", key: "GoHome")
            button("Recent", key: "AppSwitch")
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) { framesPerSecond }
        .padding(8)
    }

    private func button(_ label: String, key: String) -> some View {
        Button(label) {
            guard case .viewing(let screen) = session.state else {
                return // Intentional no-op: the button is disabled in this state.
            }
            screen.connection.pressKey(key)
        }
        .disabled(!isViewing)
        .focusable(false) // Typing keeps going to the device.
    }

    private var isViewing: Bool {
        if case .viewing = session.state {
            return true
        }
        return false
    }

    @ViewBuilder
    private var framesPerSecond: some View {
        if case .viewing(let screen) = session.state {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let frames = screen.log.framesPerSecond(now: CACurrentMediaTime())
                // A still screen sends no frames, but the user wants "1 fps" shown instead of 0.
                let shownFrames = max(frames, 1)
                Text("\(shownFrames) fps")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Room that the title bar and the buttons below the screen take from the desktop.
    private static let windowChrome: CGFloat = 110

    /// Starts with every pixel of the device on a whole number of pixels of this Mac's display, as large as fits.
    /// Any other size makes the picture blend neighbouring pixels, which makes text look blurry.
    /// If even one-to-one does not fit, the picture is made smaller to fit instead.
    private var startingSize: CGSize {
        let screen = NSScreen.main
        let desktop = screen?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let pixelsPerPoint = screen?.backingScaleFactor ?? 2
        let roomWidth = desktop.width * pixelsPerPoint / CGFloat(device.screenWidth)
        let roomHeight = (desktop.height - Self.windowChrome) * pixelsPerPoint / CGFloat(device.screenHeight)
        let wholeMultiple = min(roomWidth, roomHeight).rounded(.down)
        guard wholeMultiple >= 1 else {
            return fittedSize(on: desktop)
        }
        return CGSize(
            width: wholeMultiple * CGFloat(device.screenWidth) / pixelsPerPoint,
            height: wholeMultiple * CGFloat(device.screenHeight) / pixelsPerPoint)
    }

    /// As large as fits on the desktop, keeping the device's proportions.
    private func fittedSize(on desktop: CGSize) -> CGSize {
        let scale = min(
            desktop.width * Self.desktopShare / CGFloat(device.screenWidth),
            desktop.height * Self.desktopShare / CGFloat(device.screenHeight))
        return CGSize(width: CGFloat(device.screenWidth) * scale, height: CGFloat(device.screenHeight) * scale)
    }
}
