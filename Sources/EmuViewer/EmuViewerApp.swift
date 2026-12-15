import SwiftUI

/// Opens an Android emulator in its own window, without Android Studio.
@main
struct EmuViewerApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        Window("อุปกรณ์", id: "devices") {
            DeviceListView()
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        WindowGroup("แก้ไขอุปกรณ์", for: DeviceFormRequest.self) { $request in
            if let request {
                DeviceFormWindow(request: request)
            }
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
            CommandGroup(replacing: .newItem) {} // Windows are opened from the list only.
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let sessions = EmulatorSessions()

    func applicationShouldTerminateAfterLastWindowClosed(_ application: NSApplication) -> Bool {
        true
    }

    /// Cmd+Q must stop the emulators too, otherwise they keep running hidden.
    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await sessions.closeAll()
            application.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
