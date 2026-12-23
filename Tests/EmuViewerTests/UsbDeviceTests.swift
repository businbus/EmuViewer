import Foundation
import Testing
@testable import EmuViewer

struct ReceiptDecoderTests {
    @Test func readsTextAndCutAndSkipsCommands() {
        let data = Data([0x1B, 0x40, 0x1B, 0x61, 0x01]) + Data("SHOP\n\nTotal 10\n".utf8) + Data([0x1D, 0x56, 0x42, 0x00])

        #expect(ReceiptDecoder.blocks(in: data) == [.text("SHOP"), .text(""), .text("Total 10"), .cut])
    }

    @Test func readsThaiInUtf8AndInTheThaiCodePage() {
        let data = Data("ก\n".utf8) + Data([0xA1, 0x0A])

        #expect(ReceiptDecoder.blocks(in: data) == [.text("ก"), .text("ก")])
    }

    @Test func readsAPicture() {
        let data = Data([0x1D, 0x76, 0x30, 0x00, 0x01, 0x00, 0x02, 0x00, 0xFF, 0x0A])

        #expect(ReceiptDecoder.blocks(in: data) == [.image(widthBytes: 1, height: 2, bits: Data([0xFF, 0x0A]))])
    }

    @Test func stopsAtACutOffPicture() {
        let data = Data([0x1D, 0x76, 0x30, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x41])

        #expect(ReceiptDecoder.blocks(in: data).isEmpty)
    }
}

struct MacPrintersTests {
    @Test func readsTheQueueNames() {
        let output = """
            device for POS80: usb://Printer/POS-80?location=2100000
            device for Office: socket://192.168.1.2/
            lpstat: something else
            """

        #expect(MacPrinters.queues(in: output) == ["POS80", "Office"])
    }
}

struct LineCollectorTests {
    @Test func joinsPiecesIntoLines() {
        var lines = LineCollector()

        #expect(lines.add(Data("LED".utf8)).isEmpty)
        #expect(lines.add(Data("_ON\r\nREAD".utf8)) == ["LED_ON"])
        #expect(lines.takePending() == "READ")
        #expect(!lines.hasPending)
    }
}

@MainActor
struct PanelResizeHandleTests {
    @Test func draggingLeftWidensAndStaysInRange() {
        #expect(PanelResizeHandle.width(from: 300, draggedBy: -50) == 350)
        #expect(PanelResizeHandle.width(from: 300, draggedBy: 500) == PanelResizeHandle.widths.lowerBound)
        #expect(PanelResizeHandle.width(from: 300, draggedBy: -999) == PanelResizeHandle.widths.upperBound)
    }
}

struct ReceiptPreviewTests {
    @Test func shrinksThePaperToFitButNeverEnlargesIt() {
        #expect(ReceiptPreview.scale(fitting: 192) == 0.5)
        #expect(ReceiptPreview.scale(fitting: 900) == 1)
    }
}
