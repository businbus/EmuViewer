import AppKit
import SwiftUI

/// Tests whether Swift can show the emulator smoothly. `--measure 20` scrolls by itself for 20 seconds,
/// prints the result and quits. Without it, the window stays open for trying by hand.
@main
struct ViewerSpikeApp: App {
    @State private var model = ViewerModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular) // Needed because this is not a packaged app.
    }

    var body: some Scene {
        Window("Swift spike", id: "viewer") {
            VStack(spacing: 0) {
                ScreenView(model: model)
                    .aspectRatio(model.proportions, contentMode: .fit)
                    .frame(height: 1200) // About the size the real app opens at.
                Text(model.status)
                    .monospacedDigit()
                    .padding(8)
            }
            .task { await model.run() }
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
@Observable
final class ViewerModel {
    private(set) var status = "Connecting…"
    @ObservationIgnored let log = FrameLog()
    @ObservationIgnored let emulator: RunningEmulator
    @ObservationIgnored let renderer: ScreenRenderer
    @ObservationIgnored let connection: EmulatorConnection

    var proportions: CGFloat {
        CGFloat(emulator.screenWidth) / CGFloat(emulator.screenHeight)
    }

    init() {
        do {
            emulator = try RunningEmulator.find()
            renderer = try ScreenRenderer(width: emulator.screenWidth, height: emulator.screenHeight, log: log)
            connection = EmulatorConnection(emulator: emulator)
        } catch {
            fatalError(error.localizedDescription)
        }
    }

    func run() async {
        NSApplication.shared.activate()
        Task { await updateStatus() }
        if let seconds = Self.secondsToMeasure {
            Task { await measure(seconds: seconds) }
        }
        do {
            try await connection.run(renderer: renderer, log: log)
            status = "The emulator stopped"
        } catch {
            status = "Disconnected: \(error)"
            print(status)
        }
    }

    private static var secondsToMeasure: Double? {
        let value = UserDefaults.standard.double(forKey: "-measure") // Foundation reads "--measure 20" this way.
        return value > 0 ? value : nil
    }

    private func updateStatus() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            status = "\(log.shownDuringLastSecond(now: CACurrentMediaTime())) fps"
        }
    }

    private func measure(seconds: Double) async {
        try? await Task.sleep(for: .seconds(3)) // Let the window settle.
        log.clear()
        await FingerDrag(connection: connection, emulator: emulator).run(seconds: seconds)
        print("Viewer GPU: \(renderer.gpuName)")
        print(log.report())
        fflush(stdout)
        exit(0)
    }
}

/// Drags up and down without stopping, so that the picture changes on every frame.
struct FingerDrag {
    private static let stepMilliseconds = 8
    private static let pixelsPerStep = 8

    let connection: EmulatorConnection
    let emulator: RunningEmulator

    func run(seconds: Double) async {
        let x = emulator.screenWidth / 2
        let top = emulator.screenHeight * 3 / 10
        let bottom = emulator.screenHeight * 7 / 10
        var y = bottom
        var direction = -1
        let clock = ContinuousClock()
        let end = clock.now + .seconds(seconds)
        var next = clock.now

        while clock.now < end {
            connection.touch(x: x, y: y, pressed: true)
            y += direction * Self.pixelsPerStep
            if y <= top || y >= bottom {
                direction = -direction
            }
            next += .milliseconds(Self.stepMilliseconds)
            try? await Task.sleep(until: next, tolerance: .zero, clock: clock)
        }
        connection.touch(x: x, y: y, pressed: false)
    }
}
