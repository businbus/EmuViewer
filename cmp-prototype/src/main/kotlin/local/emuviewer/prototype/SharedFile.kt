package local.emuviewer.prototype

import java.io.File
import java.io.RandomAccessFile
import java.nio.MappedByteBuffer
import java.nio.channels.FileChannel
import java.util.UUID

/** A temporary file mapped into memory that the emulator writes each picture into. */
class SharedFile(size: Int) : AutoCloseable {
    private val file = File(System.getProperty("java.io.tmpdir"), "emuviewer-cmp-screen-${UUID.randomUUID()}.rgba")
    val contents: MappedByteBuffer

    /** The emulator wants a file URL with three slashes, which `File.toURI()` does not give. */
    val url: String get() = "file://${file.absolutePath}"

    init {
        try {
            RandomAccessFile(file, "rw").use { opened ->
                opened.setLength(size.toLong())
                contents = opened.channel.map(FileChannel.MapMode.READ_ONLY, 0, size.toLong())
            }
        } catch (error: Exception) {
            file.delete()
            throw AppError("เตรียม file สำหรับรับภาพไม่ได้ที่ ${file.path}: ${error.message}")
        }
    }

    override fun close() {
        file.delete() // The mapping itself is freed with the buffer.
    }
}
