import AppKit

/// Options for testing from the command line: `-device AGS6_API_29 -measure 20`.
enum LaunchOptions {
    static var deviceID: String? {
        UserDefaults.standard.string(forKey: "device")
    }

    /// `-headless AGS6_API_29` starts that emulator without a window as soon as the app opens.
    static var headlessDeviceID: String? {
        UserDefaults.standard.string(forKey: "headless")
    }

    static var secondsToMeasure: Double? {
        let seconds = UserDefaults.standard.double(forKey: "measure")
        return seconds > 0 ? seconds : nil
    }
}

/// Drags up and down without stopping, so that the picture changes on every frame, then prints how
/// smoothly the window showed it and quits.
@MainActor
struct SmoothnessTest {
    private static let stepMilliseconds = 8
    private static let pixelsPerStep = 8

    let device: VirtualDevice
    let screen: EmulatorSession.Screen

    static func runIfRequested(on session: EmulatorSession) async {
        guard let seconds = LaunchOptions.secondsToMeasure else {
            return // Intentional no-op: the app was opened normally.
        }
        try? await Task.sleep(nanoseconds: 4_000_000_000) // Let the window settle.
        guard case .viewing(let screen) = session.state else {
            print("The emulator must already be running before measuring")
            exit(1)
        }
        keepWindowVisible()
        screen.log.restart(keeping: seconds + 10)
        await SmoothnessTest(device: session.device, screen: screen).drag(seconds: seconds)
        print(screen.log.report())
        fflush(stdout)
        exit(0)
    }

    /// macOS shows no frames of a covered window, which would spoil the result.
    private static func keepWindowVisible() {
        for window in NSApplication.shared.windows {
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.orderFrontRegardless()
        }
    }

    private func drag(seconds: Double) async {
        let x = device.screenWidth / 2
        let top = device.screenHeight * 3 / 10
        let bottom = device.screenHeight * 7 / 10
        var y = bottom
        var direction = -1
        let clock = ContinuousClock()
        let end = clock.now + .seconds(seconds)
        var next = clock.now

        while clock.now < end {
            screen.connection.touch(x: x, y: y, pressed: true)
            y += direction * Self.pixelsPerStep
            if y <= top || y >= bottom {
                direction = -direction
            }
            next += .milliseconds(Self.stepMilliseconds)
            try? await Task.sleep(until: next, tolerance: .zero, clock: clock)
        }
        screen.connection.touch(x: x, y: y, pressed: false)
    }
}
