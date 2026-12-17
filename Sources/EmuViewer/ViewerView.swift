import QuartzCore
import SwiftUI

/// The window of one emulator: its screen with Back, Home and Recent buttons below it.
struct ViewerView: View {
    private static let desktopShare = 0.88

    @Environment(\.dismiss) private var dismiss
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
        .toolbar { ToolbarItem(placement: .automatic) { framesPerSecond } }
        .task {
            session.start()
            await SmoothnessTest.runIfRequested(on: session)
        }
        .onChange(of: isStopped) { _, stopped in
            if stopped {
                dismiss()
            }
        }
        .onDisappear {
            Task { await sessions.close(session) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.state {
        case .starting:
            VStack(spacing: 8) {
                ProgressView()
                Text("กำลังเปิด \(device.displayName)…")
                Text("ครั้งแรกอาจใช้เวลาครึ่งนาทีหรือมากกว่า")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .viewing(let screen):
            DeviceScreen(renderer: screen.renderer, input: screen.connection)
                .aspectRatio(CGFloat(device.screenWidth) / CGFloat(device.screenHeight), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
        case .failed(let message):
            ContentUnavailableView {
                Label("แสดงหน้าจอไม่ได้", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("เปิดใหม่") { session.retry() }
            }
        case .stopped:
            ProgressView() // The window closes by itself, see below.
        }
    }

    private var controls: some View {
        HStack {
            button("Back", key: "GoBack")
            button("Home", key: "GoHome")
            button("Recent", key: "AppSwitch")
        }
        .frame(maxWidth: .infinity)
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

    private var isStopped: Bool {
        if case .stopped = session.state {
            return true
        }
        return false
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

    /// As large as fits on the desktop, keeping the device's proportions.
    private var startingSize: CGSize {
        let desktop = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let scale = min(
            desktop.width * Self.desktopShare / CGFloat(device.screenWidth),
            desktop.height * Self.desktopShare / CGFloat(device.screenHeight))
        return CGSize(width: CGFloat(device.screenWidth) * scale, height: CGFloat(device.screenHeight) * scale)
    }
}
