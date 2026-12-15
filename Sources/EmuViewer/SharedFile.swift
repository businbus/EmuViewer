import Foundation

/// A temporary file mapped into memory that the emulator writes into.
final class SharedFile: @unchecked Sendable {
    let url: URL
    let contents: UnsafeRawPointer
    private let size: Int

    init(size: Int) throws {
        self.size = size
        url = FileManager.default.temporaryDirectory.appending(path: "emuviewer-screen-\(UUID().uuidString).rgba")
        let file = open(url.path, O_RDWR | O_CREAT, 0o600)
        guard file >= 0 else {
            throw AppError("สร้าง file สำหรับรับภาพไม่ได้ที่ \(url.path)")
        }
        defer { close(file) }
        guard ftruncate(file, off_t(size)) == 0,
              let memory = mmap(nil, size, PROT_READ, MAP_SHARED, file, 0), memory != MAP_FAILED else {
            unlink(url.path)
            throw AppError("เตรียม file สำหรับรับภาพไม่ได้ที่ \(url.path)")
        }
        contents = UnsafeRawPointer(memory)
    }

    deinit {
        munmap(UnsafeMutableRawPointer(mutating: contents), size)
        unlink(url.path)
    }
}
