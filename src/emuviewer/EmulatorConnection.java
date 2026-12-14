package emuviewer;

import com.android.emulator.control.EmulatorControllerGrpc;
import com.android.emulator.control.Image;
import com.android.emulator.control.ImageFormat;
import com.android.emulator.control.ImageTransport;
import com.android.emulator.control.InputEvent;
import com.android.emulator.control.KeyboardEvent;
import com.android.emulator.control.Touch;
import com.android.emulator.control.TouchEvent;
import com.android.tools.idea.io.grpc.ManagedChannel;
import com.android.tools.idea.io.grpc.Metadata;
import com.android.tools.idea.io.grpc.netty.NettyChannelBuilder;
import com.android.tools.idea.io.grpc.stub.MetadataUtils;
import com.android.tools.idea.io.grpc.stub.StreamObserver;
import com.android.tools.idea.protobuf.Empty;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.ByteOrder;
import java.nio.MappedByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.function.Consumer;

/** Receives the picture from the emulator and sends touches and keys to it. */
final class EmulatorConnection {

    private static final int BYTES_PER_PIXEL = 4;
    private static final int FINGER_PRESSURE = 512;

    private final ManagedChannel channel;
    private final EmulatorControllerGrpc.EmulatorControllerStub emulator;
    private final StreamObserver<InputEvent> input;
    private volatile boolean closed;

    EmulatorConnection(EmulatorProcess process) {
        Metadata headers = new Metadata();
        Metadata.Key<String> authorization = Metadata.Key.of("authorization", Metadata.ASCII_STRING_MARSHALLER);
        headers.put(authorization, "Bearer " + process.grpcToken());

        channel = NettyChannelBuilder.forAddress("127.0.0.1", process.grpcPort()).usePlaintext().build();
        emulator = EmulatorControllerGrpc.newStub(channel)
                .withInterceptors(MetadataUtils.newAttachHeadersInterceptor(headers))
                .withWaitForReady();
        input = emulator.streamInputEvent(new InputReplies());
    }

    /** The emulator writes each picture into a shared file, then announces it on the stream. */
    void streamScreen(ScreenFrame frame, Runnable onFrame, Consumer<Throwable> onLost) throws IOException {
        Path sharedFile = Files.createTempFile("emuviewer-screen", ".rgba");
        MappedByteBuffer sharedPixels = mapFile(sharedFile, frame.width() * frame.height() * BYTES_PER_PIXEL);
        sharedFile.toFile().deleteOnExit();

        ImageTransport transport = ImageTransport.newBuilder()
                .setChannel(ImageTransport.TransportChannel.MMAP)
                .setHandle("file://" + sharedFile)
                .build();
        ImageFormat format = ImageFormat.newBuilder()
                .setFormat(ImageFormat.ImgFormat.RGBA8888)
                .setWidth(frame.width())
                .setHeight(frame.height())
                .setTransport(transport)
                .build();

        emulator.streamScreenshot(format, new StreamObserver<>() {
            @Override
            public void onNext(Image announced) {
                frame.update(sharedPixels.duplicate().order(ByteOrder.BIG_ENDIAN).asIntBuffer());
                onFrame.run();
            }

            @Override
            public void onError(Throwable error) {
                if (closed) {
                    return; // Expected: closing the window ends the stream.
                }
                onLost.accept(error);
            }

            @Override
            public void onCompleted() {
                onError(new IOException("emulator หยุดส่งภาพ"));
            }
        });
    }

    private static MappedByteBuffer mapFile(Path file, int size) throws IOException {
        try (RandomAccessFile access = new RandomAccessFile(file.toFile(), "rw")) {
            access.setLength(size);
            return access.getChannel().map(FileChannel.MapMode.READ_WRITE, 0, size);
        }
    }

    void touch(int x, int y, boolean pressed) {
        Touch finger = Touch.newBuilder()
                .setX(x)
                .setY(y)
                .setPressure(pressed ? FINGER_PRESSURE : 0)
                .build();
        TouchEvent event = TouchEvent.newBuilder().addTouches(finger).build();
        send(InputEvent.newBuilder().setTouchEvent(event).build());
    }

    /** Names follow the web standard, for example "Enter", "GoBack" and "GoHome". */
    void pressKey(String name) {
        KeyboardEvent event = KeyboardEvent.newBuilder()
                .setEventType(KeyboardEvent.KeyEventType.keypress)
                .setKey(name)
                .build();
        send(InputEvent.newBuilder().setKeyEvent(event).build());
    }

    private synchronized void send(InputEvent event) {
        if (closed) {
            return; // Intentional no-op: the window is closing.
        }
        input.onNext(event);
    }

    synchronized void close() {
        closed = true;
        channel.shutdownNow();
    }

    /** The emulator only answers the input stream when something goes wrong. */
    private final class InputReplies implements StreamObserver<Empty> {
        @Override
        public void onNext(Empty reply) {
            // Intentional no-op: the reply carries no data.
        }

        @Override
        public void onError(Throwable error) {
            if (!closed) {
                System.err.println("Touch and keyboard input stopped: " + error);
            }
        }

        @Override
        public void onCompleted() {
            // Intentional no-op: the screen stream reports a lost emulator.
        }
    }
}
