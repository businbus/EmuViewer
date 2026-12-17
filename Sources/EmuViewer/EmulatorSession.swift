import Foundation
import os

/// One emulator that is open in a window, from starting it to stopping it.
@MainActor
@Observable
final class EmulatorSession {
    enum State {
        case starting
        case viewing(Screen)
        case failed(String)
        /// The emulator was stopped on purpose, so the window has nothing left to show.
        case stopped
    }

    /// What closing the window does to the emulator.
    enum Ending {
        /// This window started the emulator, so it stops it too.
        case stopEmulator
        /// The emulator was running before this window was opened, so it keeps running.
        case leaveRunning
    }

    struct Screen {
        let renderer: ScreenRenderer
        let connection: EmulatorConnection
        let log: FrameLog
    }

    private static let logger = Logger(subsystem: "local.emuviewer", category: "session")

    let device: VirtualDevice
    let ending: Ending
    private(set) var state = State.starting
    @ObservationIgnored private var emulator: EmulatorProcess?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(device: VirtualDevice, ending: Ending) {
        self.device = device
        self.ending = ending
    }

    func start() {
        guard work == nil else {
            return // Intentional no-op: already started.
        }
        work = Task { await run() }
    }

    /// Tries again after "แสดงหน้าจอไม่ได้". It attaches to the emulator if it still runs, or starts it again.
    func retry() {
        guard case .failed = state else {
            return // Intentional no-op: the button only exists in the failed state.
        }
        work = nil
        state = .starting
        start()
    }

    /// Closes the window's connection. The emulator stops too, unless it was running before the window was opened.
    func stop() async {
        await disconnect()
        guard ending == .stopEmulator else {
            return // Intentional no-op: the emulator belongs to whoever started it before.
        }
        await emulator?.stop()
        emulator = nil
    }

    /// Called after the emulator was stopped from somewhere else, such as the menu.
    func markStopped() async {
        await disconnect()
        state = .stopped
    }

    private func disconnect() async {
        work?.cancel()
        await work?.value
    }

    private func run() async {
        do {
            let emulator = try await EmulatorProcess.attachOrStart(device)
            guard !Task.isCancelled else {
                return // Intentional no-op: the window closed while the emulator was starting.
            }
            self.emulator = emulator
            let log = FrameLog()
            let renderer = try ScreenRenderer(width: device.screenWidth, height: device.screenHeight, log: log)
            let connection = EmulatorConnection(port: emulator.grpcPort, token: emulator.grpcToken)
            state = .viewing(Screen(renderer: renderer, connection: connection, log: log))
            do {
                try await connection.run(renderer: renderer, log: log)
            } catch {
                Self.logger.error("Connection ended: \(String(describing: error))")
            }
            fail("emulator ปิดไปแล้ว ปิดหน้าต่างนี้แล้วเปิดใหม่อีกครั้ง")
        } catch {
            Self.logger.error("Could not open \(self.device.id): \(String(describing: error))")
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        guard !Task.isCancelled else {
            return // Intentional no-op: the window is closing, so ending is expected.
        }
        state = .failed(message)
    }
}

/// The emulators that are open now.
@MainActor
final class EmulatorSessions {
    private var sessions: [VirtualDevice.ID: EmulatorSession] = [:]

    /// The session of this device's window. A new one stops the emulator when its window closes, unless the emulator
    /// is already running, because then somebody else started it, for example from the menu without a window.
    func session(for device: VirtualDevice) -> EmulatorSession {
        if let existing = sessions[device.id] {
            return existing
        }
        let alreadyRunning = EmulatorProcess.runningDeviceIDs().contains(device.id)
        let session = EmulatorSession(device: device, ending: alreadyRunning ? .leaveRunning : .stopEmulator)
        sessions[device.id] = session
        return session
    }

    /// The window of this device, if one is open.
    func existingSession(for deviceID: VirtualDevice.ID) -> EmulatorSession? {
        sessions[deviceID]
    }

    func close(_ session: EmulatorSession) async {
        await session.stop()
        sessions[session.device.id] = nil
    }

    /// Cmd+Q: stops the emulators that their own windows started. The others keep running.
    func closeAll() async {
        for session in Array(sessions.values) {
            await close(session)
        }
    }

    /// The ids of the emulators that stay running when their window closes.
    func devicesLeftRunning() -> Set<VirtualDevice.ID> {
        Set(sessions.values.filter { $0.ending == .leaveRunning }.map(\.device.id))
    }
}
