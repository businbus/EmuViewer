import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2
import QuartzCore

/// Receives the picture from the emulator and sends touches to it.
final class EmulatorConnection: Sendable {
    private typealias Controller = Android_Emulation_Control_EmulatorController
    private static let bytesPerPixel = 4
    private static let fingerPressure: Int32 = 512

    private let emulator: RunningEmulator
    private let touches: AsyncStream<Android_Emulation_Control_InputEvent>
    private let touchQueue: AsyncStream<Android_Emulation_Control_InputEvent>.Continuation

    init(emulator: RunningEmulator) {
        self.emulator = emulator
        (touches, touchQueue) = AsyncStream.makeStream()
    }

    func touch(x: Int, y: Int, pressed: Bool) {
        var finger = Android_Emulation_Control_Touch()
        finger.x = Int32(x)
        finger.y = Int32(y)
        finger.pressure = pressed ? Self.fingerPressure : 0
        var event = Android_Emulation_Control_InputEvent()
        event.touchEvent.touches = [finger]
        touchQueue.yield(event)
    }

    /// Runs until the emulator stops.
    func run(renderer: ScreenRenderer, log: FrameLog) async throws {
        let transport = try HTTP2ClientTransport.Posix(
            target: .ipv4(address: "127.0.0.1", port: emulator.grpcPort), transportSecurity: .plaintext)
        let metadata: Metadata = ["authorization": "Bearer \(emulator.grpcToken)"]

        try await withGRPCClient(transport: transport) { client in
            let controller = Controller.Client(wrapping: client)
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await self.sendTouches(controller, metadata) }
                group.addTask { try await self.receiveFrames(controller, metadata, renderer, log) }
                try await group.next()
                group.cancelAll()
            }
        }
    }

    private func sendTouches(
        _ controller: Controller.Client<HTTP2ClientTransport.Posix>, _ metadata: Metadata
    ) async throws {
        let touches = self.touches
        _ = try await controller.streamInputEvent(metadata: metadata) { writer in
            for await touch in touches {
                try await writer.write(touch)
            }
        }
    }

    /// The emulator writes each picture into a shared file, then announces it on the stream.
    private func receiveFrames(
        _ controller: Controller.Client<HTTP2ClientTransport.Posix>, _ metadata: Metadata,
        _ renderer: ScreenRenderer, _ log: FrameLog
    ) async throws {
        let sharedFile = try SharedFile(size: emulator.screenWidth * emulator.screenHeight * Self.bytesPerPixel)
        var format = Android_Emulation_Control_ImageFormat()
        format.format = .rgba8888
        format.width = UInt32(emulator.screenWidth)
        format.height = UInt32(emulator.screenHeight)
        format.transport.channel = .mmap
        format.transport.handle = sharedFile.url.absoluteString

        try await controller.streamScreenshot(format, metadata: metadata) { response in
            for try await _ in response.messages {
                let now = CACurrentMediaTime()
                log.frameReceived(at: now)
                renderer.show(sharedFile.contents, receivedAt: now)
            }
        }
    }
}

/// A file mapped into memory that the emulator writes into.
final class SharedFile: @unchecked Sendable {
    let url: URL
    let contents: UnsafeRawPointer
    private let size: Int

    init(size: Int) throws {
        self.size = size
        url = FileManager.default.temporaryDirectory.appending(path: "viewer-spike-\(UUID().uuidString).rgba")
        let file = open(url.path, O_RDWR | O_CREAT, 0o600)
        guard file >= 0 else {
            throw SpikeError("Could not create \(url.path)")
        }
        defer { close(file) }
        guard ftruncate(file, off_t(size)) == 0,
              let memory = mmap(nil, size, PROT_READ, MAP_SHARED, file, 0), memory != MAP_FAILED else {
            throw SpikeError("Could not map \(url.path)")
        }
        contents = UnsafeRawPointer(memory)
    }

    deinit {
        munmap(UnsafeMutableRawPointer(mutating: contents), size)
        unlink(url.path)
    }
}
