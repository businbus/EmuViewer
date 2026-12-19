package local.emuviewer.prototype

import com.android.emulator.control.EmulatorControllerGrpc
import com.android.emulator.control.ImageFormat
import com.android.emulator.control.ImageTransport
import com.android.emulator.control.InputEvent
import com.android.emulator.control.KeyboardEvent
import com.android.emulator.control.Touch
import com.android.emulator.control.TouchEvent
import com.google.protobuf.Empty
import io.grpc.ManagedChannel
import io.grpc.Metadata
import io.grpc.ManagedChannelBuilder
import io.grpc.stub.MetadataUtils
import io.grpc.stub.StreamObserver
import java.util.concurrent.TimeUnit
import com.android.emulator.control.Image as EmulatorImage

/** What the window can do to the device. */
interface DeviceInput {
    fun touch(x: Int, y: Int, pressed: Boolean)

    /** Names follow the web standard, for example "Enter", "GoBack" and "GoHome". */
    fun pressKey(name: String)
}

/** Receives the picture from the emulator and sends touches and keys to it. */
class EmulatorConnection(emulator: RunningEmulator) : DeviceInput, AutoCloseable {
    private val channel: ManagedChannel = ManagedChannelBuilder
        .forAddress("127.0.0.1", emulator.grpcPort)
        .usePlaintext()
        .build()
    private val controller = EmulatorControllerGrpc.newStub(channel)
        .withInterceptors(MetadataUtils.newAttachHeadersInterceptor(authorization(emulator.grpcToken)))
        .withWaitForReady() // The emulator may announce its port a moment before it answers on it.
    private var inputEvents: StreamObserver<InputEvent>? = null
    private var sharedFile: SharedFile? = null

    /** Starts both streams. [onEnded] is called once, from a gRPC thread, when the emulator stops answering. */
    @Synchronized
    fun start(frames: ScreenFrames, onEnded: (String) -> Unit) {
        val ending = OneTimeEnding(onEnded)
        inputEvents = controller.streamInputEvent(IgnoredReply(ending))
        receiveFrames(frames, ending)
    }

    @Synchronized
    override fun touch(x: Int, y: Int, pressed: Boolean) {
        val finger = Touch.newBuilder()
            .setX(x)
            .setY(y)
            .setPressure(if (pressed) FINGER_PRESSURE else 0)
        val event = InputEvent.newBuilder()
            .setTouchEvent(TouchEvent.newBuilder().addTouches(finger))
            .build()
        send(event)
    }

    @Synchronized
    override fun pressKey(name: String) {
        val key = KeyboardEvent.newBuilder()
            .setEventType(KeyboardEvent.KeyEventType.keypress)
            .setKey(name)
        val event = InputEvent.newBuilder()
            .setKeyEvent(key)
            .build()
        send(event)
    }

    @Synchronized
    override fun close() {
        inputEvents?.onCompleted()
        channel.shutdownNow()
        channel.awaitTermination(CLOSE_TIMEOUT_SECONDS, TimeUnit.SECONDS)
        sharedFile?.close()
    }

    private fun send(event: InputEvent) {
        val stream = inputEvents ?: throw IllegalStateException("touch or key sent before start()")
        stream.onNext(event) // StreamObserver is not thread safe: callers hold this object's lock.
    }

    /** The emulator writes each picture into a shared file, then announces it on the stream. */
    private fun receiveFrames(frames: ScreenFrames, ending: OneTimeEnding) {
        val file = SharedFile(frames.pictureSize)
        sharedFile = file
        val transport = ImageTransport.newBuilder()
            .setChannel(ImageTransport.TransportChannel.MMAP)
            .setHandle(file.url)
        val format = ImageFormat.newBuilder()
            .setFormat(ImageFormat.ImgFormat.RGBA8888)
            .setWidth(frames.width)
            .setHeight(frames.height)
            .setTransport(transport)
            .build()
        controller.streamScreenshot(format, FrameReceiver(frames, file, ending))
    }

    private class FrameReceiver(
        private val frames: ScreenFrames,
        private val file: SharedFile,
        private val ending: OneTimeEnding,
    ) : StreamObserver<EmulatorImage> {
        override fun onNext(value: EmulatorImage) = frames.receive(file.contents)
        override fun onError(error: Throwable) = ending.end("ภาพหยุดส่งมา: ${error.message}")
        override fun onCompleted() = ending.end("emulator ปิดไปแล้ว")
    }

    private class IgnoredReply(private val ending: OneTimeEnding) : StreamObserver<Empty> {
        override fun onNext(value: Empty) = Unit // The emulator's only reply is an empty message.
        override fun onError(error: Throwable) = ending.end("ส่ง touch ไปไม่ได้: ${error.message}")
        override fun onCompleted() = ending.end("emulator ปิดไปแล้ว")
    }

    /** Both streams are needed, so the first one to end ends the connection. */
    private class OneTimeEnding(private val onEnded: (String) -> Unit) {
        private var ended = false

        @Synchronized
        fun end(reason: String) {
            if (ended) {
                return // Intentional no-op: the other stream already reported the end.
            }
            ended = true
            onEnded(reason)
        }
    }

    private companion object {
        const val FINGER_PRESSURE = 512
        const val CLOSE_TIMEOUT_SECONDS = 2L

        fun authorization(token: String): Metadata {
            val headers = Metadata()
            headers.put(Metadata.Key.of("authorization", Metadata.ASCII_STRING_MARSHALLER), "Bearer $token")
            return headers
        }
    }
}
