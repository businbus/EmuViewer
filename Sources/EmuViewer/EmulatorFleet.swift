import AppKit
import os

/// One emulator of this Mac with what the menu and the list show about it.
struct FleetDevice: Identifiable {
    let device: VirtualDevice
    let androidName: String // For example "Android 17", or empty when the version is unknown.
    let running: RunningEmulator?
    let isStarting: Bool
    let hasWindow: Bool

    var id: VirtualDevice.ID { device.id }
    var isRunning: Bool { running != nil }

    /// Only an emulator that this app started can be viewed and stopped. The others use another sign-in.
    var canBeControlled: Bool { running?.startedByThisApp ?? false }

    /// The second line of a running emulator in the menu.
    var runningSummary: String {
        guard let running else {
            return ""
        }
        guard running.startedByThisApp else {
            return "เปิดจากที่อื่น ดูหน้าจอหรือปิดจากที่นี่ไม่ได้"
        }
        let serial = running.adbSerial ?? "กำลังเปิด"
        return hasWindow ? "\(serial), มีหน้าต่าง" : "\(serial), ไม่มีหน้าต่าง"
    }
}

/// Which emulators are running, and the actions on them that do not need a window: start without a window,
/// stop, and the questions the user is asked before. The menu and the device list both read from here.
@MainActor
@Observable
final class EmulatorFleet {
    private static let logger = Logger(subsystem: "local.emuviewer", category: "fleet")
    private static let refreshInterval: UInt64 = 2_000_000_000 // Nanoseconds.

    private(set) var devices: [FleetDevice] = []
    private(set) var problem: String?
    @ObservationIgnored private let sessions: EmulatorSessions
    @ObservationIgnored private var starting = Set<VirtualDevice.ID>()
    @ObservationIgnored private var polling: Task<Void, Never>?

    init(sessions: EmulatorSessions) {
        self.sessions = sessions
    }

    var runningCount: Int {
        devices.filter(\.isRunning).count
    }

    var runningIDs: Set<VirtualDevice.ID> {
        Set(devices.filter(\.isRunning).map(\.id))
    }

    /// Looks again every two seconds, because an emulator can also be started or stopped from somewhere else.
    func startPolling() {
        guard polling == nil else {
            return // Intentional no-op: already looking.
        }
        refresh()
        polling = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.refreshInterval)
                refresh()
            }
        }
    }

    func refresh() {
        let found: [VirtualDevice]
        do {
            found = try VirtualDevice.findAll()
            problem = nil
        } catch {
            Self.logger.error("Could not read the emulators: \(error.localizedDescription)")
            problem = error.localizedDescription
            return
        }
        let runningByID = Dictionary(uniqueKeysWithValues: EmulatorProcess.runningEmulators().map { ($0.deviceID, $0) })
        let updated = found.map { device in
            FleetDevice(
                device: device,
                androidName: androidName(of: device),
                running: runningByID[device.id],
                isStarting: starting.contains(device.id),
                hasWindow: sessions.existingSession(for: device.id) != nil)
        }
        if !updated.elementsEqual(devices, by: Self.isSame) {
            devices = updated // Only a real change wakes the views up.
        }
    }

    private static func isSame(_ a: FleetDevice, _ b: FleetDevice) -> Bool {
        a.device == b.device && a.androidName == b.androidName && a.running == b.running
            && a.isStarting == b.isStarting && a.hasWindow == b.hasWindow
    }

    private func androidName(of device: VirtualDevice) -> String {
        guard let details = try? device.readDetails() else {
            return "" // The row still shows without it.
        }
        return AndroidRelease.shortName(api: details.androidAPI)
    }

    // MARK: Start and stop

    /// Asks first if other emulators are already running, because each one takes its RAM from the Mac.
    /// Returns false if the user changed their mind.
    func confirmStart(_ device: VirtualDevice) -> Bool {
        let othersRunning = devices.filter { $0.isRunning && $0.id != device.id }.count
        guard othersRunning > 0 else {
            return true
        }
        let ram = (try? device.readDetails().ramGB).map { "\($0) GB" } ?? "อีกก้อน"
        let macRAM = ProcessInfo.processInfo.physicalMemory / 1_073_741_824
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "เปิด \(device.displayName) เพิ่มอีกเครื่องไหม"
        alert.informativeText = "ตอนนี้เปิดอยู่ \(othersRunning) เครื่อง เครื่องนี้ใช้ RAM \(ram) จาก RAM ของ Mac \(macRAM) GB "
            + "ถ้าเครื่องเริ่มช้าหรือกระตุก ให้ปิดเครื่องอื่นก่อน"
        alert.addButton(withTitle: "เปิดเพิ่ม")
        alert.addButton(withTitle: "ยกเลิก")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// For the command line: starts the emulator with this id, if it exists.
    func startWithoutWindow(deviceID: String) async {
        guard let device = try? VirtualDevice.findAll().first(where: { $0.id == deviceID }) else {
            tell("ไม่เจอ emulator ชื่อ \(deviceID)", "ตรวจชื่อที่ใส่หลัง -headless")
            return
        }
        await startWithoutWindow(device)
    }

    /// Starts the emulator with no window. Fails with a message the user can read.
    func startWithoutWindow(_ device: VirtualDevice) async {
        guard confirmStart(device) else {
            return
        }
        starting.insert(device.id)
        refresh()
        defer {
            starting.remove(device.id)
            refresh()
        }
        do {
            _ = try await EmulatorProcess.attachOrStart(device, headless: true)
        } catch {
            Self.logger.error("Could not start \(device.id): \(String(describing: error))")
            tell("เปิด \(device.displayName) ไม่ได้", error.localizedDescription)
        }
    }

    /// Stops the emulator and closes its window. Does nothing to an emulator that something else started.
    func stop(_ device: VirtualDevice) async {
        if let session = sessions.existingSession(for: device.id) {
            await session.markStopped()
        }
        do {
            try await EmulatorProcess.attach(device)?.stop()
        } catch {
            Self.logger.error("Could not stop \(device.id): \(String(describing: error))")
            tell("ปิด \(device.displayName) ไม่ได้", error.localizedDescription)
        }
        refresh()
    }

    private func tell(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    // MARK: Quit

    /// The emulators of this app that will still be running after their windows close.
    func devicesThatOutliveWindows() -> [FleetDevice] {
        let leftByWindows = sessions.devicesLeftRunning()
        return devices.filter { device in
            guard device.running?.startedByThisApp == true else {
                return false
            }
            return !device.hasWindow || leftByWindows.contains(device.id)
        }
    }

    /// The answers to "quit EmuViewer?" while emulators are running without a window.
    enum QuitChoice {
        case stopAndQuit
        case leaveRunning
        case cancel
    }

    func askBeforeQuit(staying: [FleetDevice]) -> QuitChoice {
        let names = staying.map { "\($0.device.displayName) \($0.androidName)" }.joined(separator: ", ")
        let alert = NSAlert()
        alert.messageText = "ออกจาก EmuViewer ไหม"
        alert.informativeText = staying.count == 1
            ? "\(names) ยังเปิดอยู่แบบไม่มีหน้าต่าง"
            : "\(names) ยังเปิดอยู่แบบไม่มีหน้าต่าง รวม \(staying.count) เครื่อง"
        alert.addButton(withTitle: "ปิดเครื่องแล้วออก")
        alert.addButton(withTitle: "ปล่อยให้ทำงานต่อ")
        alert.addButton(withTitle: "ยกเลิก")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .stopAndQuit
        case .alertSecondButtonReturn:
            return .leaveRunning
        default:
            return .cancel
        }
    }

    func stopAll(_ stopping: [FleetDevice]) async {
        for device in stopping {
            await stop(device.device)
        }
    }
}
