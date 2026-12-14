import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2
import QuartzCore

/// What the window can do to the device.
@MainActor
protocol DeviceInput {
    func touch(x: Int, y: Int, pressed: Bool)
    /// Names follow the web standard, for example "Enter", "GoBack" and "GoHome".
    func pressKey(_ name: String)
}

/// Receives the picture from the emulator and sends touches and keys to it.
final class EmulatorConnection: DeviceInput, Sendable {
    private typealias Controller = Android_Emulation_Control_EmulatorController
    private typealias InputEvent = Android_Emulation_Control_InputEvent
    private static let bytesPerPixel = 4
    private static let fingerPressure: Int32 = 512

    private let port: Int
    private let metadata: Metadata
    private let inputEvents: AsyncStream<InputEvent>
    private let inputQueue: AsyncStream<InputEvent>.Continuation

    init(port: Int, token: String) {
        self.port = port
        metadata = ["authorization": "Bearer \(token)"]
        (inputEvents, inputQueue) = AsyncStream.makeStream()
    }

    func touch(x: Int, y: Int, pressed: Bool) {
        var finger = Android_Emulation_Control_Touch()
        finger.x = Int32(x)
        finger.y = Int32(y)
        finger.pressure = pressed ? Self.fingerPressure : 0
        var event = InputEvent()
        event.touchEvent.touches = [finger]
        inputQueue.yield(event)
    }

    func pressKey(_ name: String) {
        var event = InputEvent()
        event.keyEvent.eventType = .keypress
        event.keyEvent.key = name
        inputQueue.yield(event)
    }

    /// Runs until the emulator stops or the task is cancelled.
    func run(renderer: ScreenRenderer, log: FrameLog) async throws {
        let transport = try HTTP2ClientTransport.Posix(
            target: .ipv4(address: "127.0.0.1", port: port), transportSecurity: .plaintext)

        try await withGRPCClient(transport: transport) { client in
            let controller = Controller.Client(wrapping: client)
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await self.sendInput(controller) }
                group.addTask { try await self.receiveFrames(controller, renderer, log) }
                try await group.next() // Both are needed, so the first one to end ends the connection.
                group.cancelAll()
            }
        }
    }

    /// The emulator may announce its port a moment before it answers on it.
    private static var waitForEmulator: CallOptions {
        var options = CallOptions.defaults
        options.waitForReady = true
        return options
    }

    private func sendInput(_ controller: Controller.Client<HTTP2ClientTransport.Posix>) async throws {
        let inputEvents = self.inputEvents
        _ = try await controller.streamInputEvent(metadata: metadata, options: Self.waitForEmulator) { writer in
            for await event in inputEvents {
                try await writer.write(event)
            }
        }
    }

    /// The emulator writes each picture into a shared file, then announces it on the stream.
    private func receiveFrames(
        _ controller: Controller.Client<HTTP2ClientTransport.Posix>, _ renderer: ScreenRenderer, _ log: FrameLog
    ) async throws {
        let sharedFile = try SharedFile(size: renderer.pictureWidth * renderer.pictureHeight * Self.bytesPerPixel)
        var format = Android_Emulation_Control_ImageFormat()
        format.format = .rgba8888
        format.width = UInt32(renderer.pictureWidth)
        format.height = UInt32(renderer.pictureHeight)
        format.transport.channel = .mmap
        format.transport.handle = sharedFile.url.absoluteString

        try await controller.streamScreenshot(
            format, metadata: metadata, options: Self.waitForEmulator
        ) { response in
            for try await _ in response.messages {
                let now = CACurrentMediaTime()
                log.frameReceived(at: now)
                renderer.show(sharedFile.contents, receivedAt: now)
            }
        }
    }
}
