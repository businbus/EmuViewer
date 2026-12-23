import QuartzCore
import SwiftUI

/// The window of one emulator: its screen with Back, Home and Recent buttons below it.
struct ViewerView: View {
    private static let desktopShare = 0.88
    private static let usbPanelWidth: CGFloat = 300

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    let session: EmulatorSession
    let sessions: EmulatorSessions
    @State private var apk = ApkInstaller()
    @State private var isDropTargeted = false
    @State private var usb = UsbPlug()
    @State private var isShowingUsb = false
    /// How much the window was widened for the panel, to take back when it closes.
    @State private var addedWidth: CGFloat = 0
    @State private var panelWidth = Self.usbPanelWidth
    @State private var rotation = ScreenRotation.none
    /// The space the device's screen has now, so turning it can swap the window's shape.
    @State private var screenArea = CGSize.zero

    private var device: VirtualDevice { session.device }

    var body: some View {
        // Not `.inspector`: it reports no ideal size, so every window opened as small as it could be.
        HStack(spacing: 0) {
            screenAndButtons
            if isShowingUsb {
                PanelResizeHandle(width: $panelWidth)
                UsbPanelView(plug: usb, serial: { adbSerial })
                    .frame(width: panelWidth)
            }
        }
        .navigationTitle(device.displayName)
        .toolbar {
            ToolbarItem(placement: .automatic) { framesPerSecond }
            ToolbarItem(placement: .automatic) {
                Button("หมุนจอ", systemImage: "rotate.left", action: turnScreen)
                    .help("หมุนภาพไปทางซ้าย 90°")
            }
            ToolbarItem(placement: .automatic) {
                Button("Logcat", systemImage: "text.alignleft") {
                    openWindow(value: LogcatRequest(deviceID: device.id, title: device.displayName))
                }
            }
            ToolbarItem(placement: .automatic) {
                Toggle("อุปกรณ์ USB จำลอง", systemImage: "powerplug", isOn: $isShowingUsb)
                    .help("Arduino และเครื่องพิมพ์จำลอง")
            }
        }
        .task {
            await restoreRotation()
        }
        .task {
            session.start()
            await SmoothnessTest.runIfRequested(on: session)
        }
        .onChange(of: isShowingUsb) { _, shown in
            resizeForUsbPanel(shown: shown)
        }
        .onChange(of: isStopped) { _, stopped in
            if stopped {
                dismiss()
            }
        }
        .alert(failureTitle, isPresented: isShowingFailure) {
            Button("ตกลง") { apk.dismiss() }
        } message: {
            Text(failureMessage)
        }
        .onDisappear {
            usb.unplugAll()
            Task { await sessions.close(session) }
        }
    }

    private var adbSerial: String? {
        EmulatorProcess.runningEmulators().first { $0.deviceID == device.id }?.adbSerial
    }

    private var screenAndButtons: some View {
        VStack(spacing: 0) {
            content
                .frame(
                    minWidth: 200, idealWidth: startingSize.width, maxWidth: .infinity,
                    minHeight: 200, idealHeight: startingSize.height, maxHeight: .infinity)
                .onGeometryChange(for: CGSize.self, of: \.size) { screenArea = $0 }
                .dropDestination(for: URL.self, action: dropApks, isTargeted: { isDropTargeted = $0 })
                .overlay { apkOverlay }
            Divider()
            controls
        }
    }

    /// Widens the window for the panel so the device's screen keeps its size. macOS may do this itself to fit
    /// the panel, so this only acts if the width did not change.
    private func resizeForUsbPanel(shown: Bool) {
        guard let window = NSApp.keyWindow, let desktop = window.screen?.visibleFrame else {
            return // Intentional no-op: the panel then shares the window as it is.
        }
        let widthBefore = window.frame.width
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000) // Gives SwiftUI time to lay out the panel.
            var frame = window.frame
            guard frame.width == widthBefore else {
                return // Intentional no-op: macOS already resized the window.
            }
            if shown {
                addedWidth = min(panelWidth, desktop.width - frame.width)
                frame.size.width += addedWidth
                frame.origin.x = min(frame.origin.x, desktop.maxX - frame.width)
            } else {
                frame.size.width -= addedWidth
                addedWidth = 0
            }
            window.setFrame(frame, display: true, animate: true)
        }
    }

    // MARK: Turning the screen

    private var shownScreenSize: CGSize {
        rotation.shown(CGSize(width: device.screenWidth, height: device.screenHeight))
    }

    /// Turns the picture, and gives the window the matching shape: a tall screen area becomes a wide one.
    private func turnScreen() {
        rotation = rotation.turnedLeft
        rotation.save(for: device.id)
        swapWindowShape()
    }

    /// Opens the window turned as it was last time.
    private func restoreRotation() async {
        rotation = ScreenRotation.saved(for: device.id)
        try? await Task.sleep(nanoseconds: 400_000_000) // Gives SwiftUI time to lay out the window.
        let isWideArea = screenArea.width > screenArea.height
        if isWideArea != (shownScreenSize.width > shownScreenSize.height) {
            swapWindowShape()
        }
    }

    private func swapWindowShape() {
        guard let window = NSApp.keyWindow, window.title == device.displayName,
              let desktop = window.screen?.visibleFrame, screenArea.width > 0, screenArea.height > 0 else {
            return // Intentional no-op: the picture is still turned, inside the window as it is.
        }
        // Everything around the screen keeps its size: the title bar, the buttons and the panel.
        let around = CGSize(width: window.frame.width - screenArea.width, height: window.frame.height - screenArea.height)
        let swapped = CGSize(width: screenArea.height, height: screenArea.width)
        let scale = min(1, (desktop.width - around.width) / swapped.width, (desktop.height - around.height) / swapped.height)
        var frame = window.frame
        frame.size = CGSize(width: swapped.width * scale + around.width, height: swapped.height * scale + around.height)
        frame.origin.x = max(desktop.minX, min(frame.origin.x, desktop.maxX - frame.width))
        frame.origin.y = max(desktop.minY, window.frame.maxY - frame.height) // The title bar stays where it is.
        window.setFrame(frame, display: true, animate: true)
    }

    // MARK: Dropped APK files

    private func dropApks(_ urls: [URL], _ location: CGPoint) -> Bool {
        guard isViewing, !apk.isInstalling else {
            return false // A device that is still starting, or busy with an install, takes no files.
        }
        let serial = adbSerial
        Task { await apk.install(urls, serial: serial) }
        return true
    }

    @ViewBuilder
    private var apkOverlay: some View {
        if case .installing(let file, let number, let total) = apk.state {
            bottomStatus {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("กำลังติดตั้ง \(file)").fontWeight(.semibold)
                    if total > 1 {
                        Text("ไฟล์ที่ \(number) จาก \(total)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } else if case .done(let file) = apk.state {
            bottomStatus {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ติดตั้ง \(file) แล้ว").fontWeight(.semibold)
                    Text("เปิดได้จากรายการแอปในเครื่อง").font(.caption).foregroundStyle(.secondary)
                }
            }
            .task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                apk.dismiss()
            }
        } else if isDropTargeted, isViewing {
            dropTarget
        }
    }

    /// The screen goes dark with a blue edge, and a card in the middle says to let go.
    private var dropTarget: some View {
        ZStack {
            Color.black.opacity(0.45)
            Rectangle().strokeBorder(Color.accentColor, lineWidth: 3)
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.to.line").font(.largeTitle).foregroundStyle(.tint)
                Text("ปล่อยเพื่อติดตั้ง").fontWeight(.semibold)
                Text("ไฟล์ .apk").font(.caption).foregroundStyle(.secondary)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
        .allowsHitTesting(false) // The drop must reach the screen below.
    }

    /// A card along the bottom of the screen, as in the design.
    private func bottomStatus<Body: View>(@ViewBuilder _ body: () -> Body) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 12, content: body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(16)
        }
    }

    private var failure: (file: String, reason: String, code: String?)? {
        if case .failed(let file, let reason, let code) = apk.state {
            return (file, reason, code)
        }
        return nil
    }

    private var failureTitle: String {
        "ติดตั้ง \(failure?.file ?? "") ไม่สำเร็จ"
    }

    private var failureMessage: String {
        guard let failure else {
            return ""
        }
        return failure.code.map { "\(failure.reason)\n\($0)" } ?? failure.reason
    }

    private var isShowingFailure: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { apk.dismiss() } })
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
            DeviceScreen(renderer: screen.renderer, input: screen.connection, rotation: rotation)
                .aspectRatio(shownScreenSize.width / shownScreenSize.height, contentMode: .fit)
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
        let screen = shownScreenSize
        let scale = min(
            desktop.width * Self.desktopShare / screen.width,
            desktop.height * Self.desktopShare / screen.height)
        return CGSize(width: screen.width * scale, height: screen.height * scale)
    }
}
