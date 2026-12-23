import Foundation

/// One part of a receipt, as far as the preview can show it.
enum ReceiptBlock: Equatable {
    case text(String)
    /// A black and white picture: `widthBytes * 8` dots wide, one bit per dot, 1 is black.
    case image(widthBytes: Int, height: Int, bits: Data)
    case cut
}

/// Reads ESC/POS well enough to preview a receipt: its text, pictures (GS v 0) and cuts. Fonts, sizes, barcodes
/// and QR codes are left out. The data sent to a real printer is never changed.
struct ReceiptDecoder {
    private static let escape: UInt8 = 0x1B
    private static let group: UInt8 = 0x1D
    private static let lineFeed: UInt8 = 0x0A

    /// How many bytes follow "ESC x" for the commands that always have the same length.
    private static let escapeArguments: [UInt8: Int] = [
        0x40: 0, 0x32: 0, 0x20: 1, 0x21: 1, 0x2D: 1, 0x33: 1, 0x45: 1, 0x47: 1, 0x4A: 1, 0x4D: 1, 0x52: 1,
        0x56: 1, 0x61: 1, 0x64: 1, 0x74: 1, 0x7B: 1, 0x24: 2, 0x5C: 2, 0x63: 2, 0x70: 3,
    ]
    /// The same for "GS x".
    private static let groupArguments: [UInt8: Int] = [
        0x21: 1, 0x42: 1, 0x48: 1, 0x66: 1, 0x68: 1, 0x77: 1, 0x4C: 2, 0x57: 2,
    ]

    private let bytes: [UInt8]
    private var index = 0
    private var line: [UInt8] = []
    private var blocks: [ReceiptBlock] = []

    private init(_ data: Data) {
        bytes = Array(data)
    }

    static func blocks(in data: Data) -> [ReceiptBlock] {
        var decoder = ReceiptDecoder(data)
        decoder.readAll()
        return decoder.blocks
    }

    private mutating func readAll() {
        while let byte = next() {
            switch byte {
            case Self.escape: readEscape()
            case Self.group: readGroup()
            case Self.lineFeed: endLine(keepingEmpty: true)
            case 0x10: skip(2) // DLE EOT n asks for the status.
            case 0x1C: skip(1) // FS . and FS & switch Chinese characters off and on.
            case 0x00..<0x20: continue
            default: line.append(byte)
            }
        }
        endLine(keepingEmpty: false)
    }

    private mutating func readEscape() {
        guard let command = next() else {
            return // The job ends inside a command.
        }
        if command == 0x2A { // ESC * is an older way to send a picture, one strip at a time. It is skipped.
            let mode = next() ?? 0
            let width = number()
            skip(width * (mode >= 32 ? 3 : 1))
            return
        }
        if command == 0x64 { // ESC d n feeds n lines.
            endLine(keepingEmpty: false)
        }
        skip(Self.escapeArguments[command] ?? 0)
    }

    private mutating func readGroup() {
        guard let command = next() else {
            return // The job ends inside a command.
        }
        switch command {
        case 0x56: // GS V cuts the paper. Modes 65 and above are followed by a feed length.
            let mode = next() ?? 0
            skip(mode >= 65 ? 1 : 0)
            endLine(keepingEmpty: false)
            blocks.append(.cut)
        case 0x76:
            readPicture()
        case 0x28: // GS ( x pL pH ...: QR codes and settings.
            skip(1)
            skip(number())
        case 0x6B: // GS k prints a barcode.
            readBarcode()
        default:
            skip(Self.groupArguments[command] ?? 0)
        }
    }

    /// GS v 0 m xL xH yL yH, then the dots row by row.
    private mutating func readPicture() {
        skip(2)
        let widthBytes = number()
        let height = number()
        let size = widthBytes * height
        guard size > 0, index + size <= bytes.count else {
            index = bytes.count // Cut off: there is nothing left to show.
            return
        }
        endLine(keepingEmpty: false)
        blocks.append(.image(widthBytes: widthBytes, height: height, bits: Data(bytes[index..<index + size])))
        index += size
    }

    private mutating func readBarcode() {
        let mode = next() ?? 0
        if mode >= 65 {
            skip(Int(next() ?? 0))
            return
        }
        while let byte = next(), byte != 0 {}
    }

    private mutating func endLine(keepingEmpty: Bool) {
        guard !line.isEmpty || keepingEmpty else {
            return
        }
        blocks.append(.text(Self.decode(line)))
        line = []
    }

    /// Apps send Thai either as UTF-8 or as the Thai code page that receipt printers use.
    private static func decode(_ line: [UInt8]) -> String {
        if let text = String(bytes: line, encoding: .utf8) {
            return text
        }
        let thai = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosThai.rawValue))
        return String(bytes: line, encoding: String.Encoding(rawValue: thai)) ?? String(decoding: line, as: UTF8.self)
    }

    private mutating func next() -> UInt8? {
        guard index < bytes.count else {
            return nil
        }
        defer { index += 1 }
        return bytes[index]
    }

    /// Two bytes, the low one first.
    private mutating func number() -> Int {
        let low = Int(next() ?? 0)
        let high = Int(next() ?? 0)
        return low + high * 256
    }

    private mutating func skip(_ count: Int) {
        index = min(index + count, bytes.count)
    }
}
