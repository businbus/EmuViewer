import SwiftUI

/// Opens an Android emulator in its own window, without Android Studio.
@main
struct EmuViewerApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var catalog = DeviceCatalog()

    var body: some Scene {
        Window("อุปกรณ์", id: "devices") {
            DeviceListView()
                .environment(catalog)
                .environment(appDelegate.fleet)
                .environment(appDelegate.installer)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        WindowGroup("แก้ไขอุปกรณ์", for: DeviceFormRequest.self) { $request in
            if let request {
                DeviceFormWindow(request: request)
                    .environment(catalog)
                    .environment(appDelegate.installer)
            }
        }
        .defaultWindowPlacement { content, context in
            // Without this each window opens a little lower than the last one and the bottom runs off the screen.
            let contentArea = CGRect(origin: .zero, size: content.sizeThatFits(.unspecified))
            let windowSize = NSWindow.frameRect(forContentRect: contentArea, styleMask: .titled).size
            let screenHeight = context.defaultDisplay.visibleRect.height
            return WindowPlacement(.center, size: CGSize(width: windowSize.width, height: min(windowSize.height, screenHeight)))
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        Window("ตั้งค่าครั้งแรก", id: "setup") {
            SetupView()
                .environment(appDelegate.installer)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        Window("ติดตั้ง Android", id: "install-android") {
            InstallAndroidView()
                .environment(appDelegate.installer)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        WindowGroup(for: VirtualDevice.self) { $device in
            if let device {
                ViewerView(session: appDelegate.sessions.session(for: device), sessions: appDelegate.sessions)
            }
        }
        .defaultWindowPlacement { content, _ in
            // The size given here includes the title bar.
            let contentArea = CGRect(origin: .zero, size: content.sizeThatFits(.unspecified))
            return WindowPlacement(size: NSWindow.frameRect(forContentRect: contentArea, styleMask: .titled).size)
        }
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {} // Windows are opened from the list or the menu only.
        }

        MenuBarExtra {
            MenuBarContent(fleet: appDelegate.fleet, installer: appDelegate.installer)
        } label: {
            MenuBarIcon(fleet: appDelegate.fleet)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let sessions: EmulatorSessions
    let fleet: EmulatorFleet
    let installer = AndroidInstaller()

    override init() {
        let sessions = EmulatorSessions()
        self.sessions = sessions
        fleet = EmulatorFleet(sessions: sessions)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        fleet.startPolling()
        if let deviceID = LaunchOptions.headlessDeviceID {
            Task { await fleet.startWithoutWindow(deviceID: deviceID) }
        }
    }

    /// The app stays in the menu bar with no window open.
    func applicationShouldTerminateAfterLastWindowClosed(_ application: NSApplication) -> Bool {
        false
    }

    /// Quitting stops the emulators that have a window. The ones without a window stay running only if the user says so.
    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        let staying = fleet.devicesThatOutliveWindows()
        var alsoStop: [FleetDevice] = []
        if !staying.isEmpty {
            switch fleet.askBeforeQuit(staying: staying) {
            case .cancel:
                return .terminateCancel
            case .stopAndQuit:
                alsoStop = staying
            case .leaveRunning:
                break
            }
        }
        Task {
            await installer.cancelAndWait() // An unfinished install would leave half a download behind.
            await fleet.stopAll(alsoStop)
            await sessions.closeAll()
            application.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
