import AppKit
import SwiftUI

/// The icon in the menu bar: a phone, and how many emulators are running.
struct MenuBarIcon: View {
    let fleet: EmulatorFleet

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "iphone")
            if fleet.runningCount > 0 {
                Text("\(fleet.runningCount)")
            }
        }
    }
}

/// The menu under the icon: the emulators with what can be done to each, then the app's own commands.
struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    let fleet: EmulatorFleet
    let installer: AndroidInstaller
    let navigator: Navigator

    var body: some View {
        if let problem = fleet.problem {
            Text(problem)
        }
        if installer.isBusy, let job = installer.job {
            Text(installer.percent.map { "กำลังติดตั้ง \(job.title)  \($0)%" } ?? "กำลังติดตั้ง \(job.title)")
        }
        if !runningDevices.isEmpty {
            Section("เปิดอยู่") {
                ForEach(runningDevices) { runningMenu($0) }
            }
        }
        if !stoppedDevices.isEmpty {
            Section("ปิดอยู่") {
                ForEach(stoppedDevices) { stoppedMenu($0) }
            }
        }
        Divider()
        commands
    }

    private var runningDevices: [FleetDevice] {
        fleet.devices.filter(\.isRunning)
    }

    private var stoppedDevices: [FleetDevice] {
        fleet.devices.filter { !$0.isRunning }
    }

    private func title(_ device: FleetDevice) -> String {
        device.androidName.isEmpty ? device.device.displayName : "\(device.device.displayName) \(device.androidName)"
    }

    private func runningMenu(_ device: FleetDevice) -> some View {
        Menu(title(device)) {
            Text(device.runningSummary)
            Divider()
            Button("ดูหน้าจอ") { showScreen(of: device.device) }
                .disabled(!device.canBeControlled || device.isStarting)
            Button("ดู Logcat") { showLogcat(of: device.device) }
                .disabled(device.running?.adbSerial == nil)
            Button("ปิดเครื่อง") { Task { await fleet.stop(device.device) } }
                .disabled(!device.canBeControlled)
        }
    }

    private func stoppedMenu(_ device: FleetDevice) -> some View {
        Menu(device.isStarting ? "\(title(device)) (กำลังเปิด…)" : title(device)) {
            Button("เปิดพร้อมหน้าต่าง") { openWithWindow(device.device) }
            Button("เปิดแบบไม่มีหน้าต่าง") { Task { await fleet.startWithoutWindow(device.device) } }
        }
        .disabled(device.isStarting)
    }

    @ViewBuilder
    private var commands: some View {
        Button("จัดการอุปกรณ์…") { bringToFront { openWindow(id: "devices") } }
        Button("ติดตั้ง Android…", action: showInstaller)
        Toggle("เปิดพร้อมเครื่อง", isOn: loginItemBinding)
        Divider()
        Button("ออกจาก EmuViewer") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    // MARK: Actions

    private func showScreen(of device: VirtualDevice) {
        bringToFront { openWindow(value: device) }
    }

    private func showLogcat(of device: VirtualDevice) {
        bringToFront { openWindow(value: LogcatRequest(deviceID: device.id, title: device.displayName)) }
    }

    private func openWithWindow(_ device: VirtualDevice) {
        guard fleet.confirmStart(device) else {
            return
        }
        bringToFront { openWindow(value: device) }
    }

    /// The app has no window of its own to be in front, so a window opened from the menu would stay behind other apps.
    /// Something already open on the list window (a form with typed values, for example) is not replaced.
    private func showInstaller() {
        if navigator.sheet == nil {
            navigator.sheet = ListSheet.forInstalling
        }
        bringToFront { openWindow(id: "devices") }
    }

    private func bringToFront(_ open: () -> Void) {
        NSApplication.shared.activate()
        open()
    }

    private var loginItemBinding: Binding<Bool> {
        Binding(
            get: { LoginItem.isEnabled },
            set: { turnOn in
                do {
                    try LoginItem.set(enabled: turnOn)
                } catch {
                    let alert = NSAlert()
                    alert.messageText = "ตั้งให้เปิดพร้อมเครื่องไม่ได้"
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
            })
    }
}
