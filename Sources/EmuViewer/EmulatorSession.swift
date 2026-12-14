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
    }

    struct Screen {
        let renderer: ScreenRenderer
        let connection: EmulatorConnection
        let log: FrameLog
    }

    private static let logger = Logger(subsystem: "local.emuviewer", category: "session")

    let device: VirtualDevice
    private(set) var state = State.starting
    @ObservationIgnored private var emulator: EmulatorProcess?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(device: VirtualDevice) {
        self.device = device
    }

    func start() {
        guard work == nil else {
            return // Intentional no-op: already started.
        }
        work = Task { await run() }
    }

    /// Returns after the emulator has stopped.
    func stop() async {
        work?.cancel()
        await work?.value
        await emulator?.stop()
        emulator = nil
    }

    private func run() async {
        do {
            let emulator = try await EmulatorProcess.attachOrStart(device)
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

    func session(for device: VirtualDevice) -> EmulatorSession {
        if let existing = sessions[device.id] {
            return existing
        }
        let session = EmulatorSession(device: device)
        sessions[device.id] = session
        return session
    }

    func close(_ session: EmulatorSession) async {
        await session.stop()
        sessions[session.device.id] = nil
    }

    func closeAll() async {
        for session in Array(sessions.values) {
            await close(session)
        }
    }
}
