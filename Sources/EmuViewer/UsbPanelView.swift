import SwiftUI

/// The panel on the right of a device window that plugs a pretend USB device into the emulator.
struct UsbPanelView: View {
    @Bindable var plug: UsbPlug
    /// The adb name of this emulator. Asked when plugging, because it is not known while the device starts.
    let serial: () -> String?

    @AppStorage(UsbPlug.printerQueueKey) private var queue = ""
    @State private var queues: [String] = []
    @State private var queuesProblem: String?
    @State private var outgoing = ""
    /// How small the receipt paper is drawn to fit the panel.
    @State private var paperScale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("อุปกรณ์ USB จำลอง", selection: $plug.kind) {
                ForEach(UsbGadgetKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            status
            switch plug.kind {
            case .arduino: arduino
            case .printer: printer
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// One card, with each name on the left and its value or button on the right.
    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupBox {
                VStack(spacing: 6) {
                    row { statusLabel } value: { plugButton }
                    Divider()
                    row { Text("อุปกรณ์") } value: { value(plug.kind.deviceName) }
                    Divider()
                    switch plug.kind {
                    case .arduino:
                        row { Text("baud ที่ app ตั้ง") } value: { value(plug.baud.map(String.init) ?? "ยังไม่ตั้ง") }
                    case .printer:
                        row { Text("ปลายทาง") } value: { destination }
                    }
                }
                .padding(4)
            }
            if plug.devices.count > 1 {
                Text("เสียบอยู่ทั้งสองอย่าง Android เห็นเป็นเครื่องเดียว (2341:0043) ที่มีทั้ง serial และ printer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if case .failed(let message) = plug.state {
                Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            } else if plug.devices.isEmpty {
                Text("การเสียบครั้งแรก บริการของ Android จะรีสตาร์ท และ app ที่เปิดอยู่จะถูกปิด แล้วจะลง \(UsbGadgetSetup.demoAppName) ไว้ให้ลอง")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row<Name: View, Value: View>(
        @ViewBuilder _ name: () -> Name, @ViewBuilder value: () -> Value
    ) -> some View {
        HStack {
            name()
            Spacer()
            value()
        }
        .frame(minHeight: 24)
    }

    private func value(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).textSelection(.enabled)
    }

    @ViewBuilder
    private var plugButton: some View {
        if plug.isPlugged(plug.kind) {
            Button("ถอดสาย") { plug.unplug(plug.kind, serial: serial()) }
        } else {
            Button(plug.kind == .arduino ? "เสียบ Arduino" : "เสียบเครื่องพิมพ์") { plug.plug(plug.kind, serial: serial()) }
                .disabled(plug.state == .plugging)
                .help(plug.devices.isEmpty ? "" : "อุปกรณ์ที่เสียบอยู่จะหลุดแล้วต่อใหม่ app ต้องกดเชื่อมต่ออีกครั้ง")
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        if !plug.isPlugged(plug.kind) {
            Label("ไม่ได้เสียบ", systemImage: "circle").foregroundStyle(.secondary)
        } else if plug.state == .plugging {
            ProgressView().controlSize(.small)
            Text("กำลังเสียบ…")
        } else {
            Label("เสียบอยู่", systemImage: "circle.fill").foregroundStyle(.green)
        }
    }

    // MARK: Arduino

    @ViewBuilder
    private var arduino: some View {
        logBox(isEmpty: plug.messages.isEmpty, emptyText: "ยังไม่มีข้อความ") {
            List(plug.messages) { message in
                HStack(alignment: .firstTextBaseline) {
                    Text(message.fromApp ? "app" : "Arduino")
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .leading)
                    Text(message.text).textSelection(.enabled)
                }
                .font(.system(size: 11, design: .monospaced))
                .listRowSeparator(.hidden)
            }
            .defaultScrollAnchor(.bottom)
        }

        sendBar
    }

    /// Clearing, typing and sending share one row, so the messages get the rest of the height.
    private var sendBar: some View {
        HStack(spacing: 8) {
            Button("ล้างข้อความ", systemImage: "trash") { plug.clearMessages() }
                .labelStyle(.iconOnly)
                .help("ล้างข้อความ")
                .disabled(plug.messages.isEmpty)
            TextField("ส่งให้ app", text: $outgoing, prompt: Text("ส่งให้ app…"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(send)
                .disabled(!canSend)
            Button("ส่ง", action: send)
                .disabled(!canSend || outgoing.isEmpty)
        }
        .controlSize(.large)
    }

    private var canSend: Bool {
        plug.state == .plugged && plug.isPlugged(.arduino)
    }

    /// The rounded box that fills the rest of the panel, the same shape as the card above it.
    private func logBox<Content: View>(
        isEmpty: Bool, emptyText: String, @ViewBuilder _ content: () -> Content
    ) -> some View {
        GroupBox {
            content()
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if isEmpty {
                        Text(emptyText).foregroundStyle(.secondary)
                    }
                }
        }
    }

    private func send() {
        plug.send(outgoing)
        outgoing = ""
    }

    // MARK: Receipt printer

    private var destination: some View {
        Picker("ปลายทาง", selection: $queue) {
            Text("เก็บดูอย่างเดียว").tag("")
            ForEach(queues, id: \.self) { name in
                Text(name).tag(name)
            }
            if !queue.isEmpty, !queues.contains(queue) {
                Text("\(queue) (ไม่เจอ)").tag(queue)
            }
        }
        .labelsHidden()
        .fixedSize()
        .task { await loadQueues() }
    }

    @ViewBuilder
    private var printer: some View {
        if let queuesProblem {
            Text(queuesProblem).font(.caption).foregroundStyle(.red)
        }

        logBox(isEmpty: plug.jobs.isEmpty, emptyText: "ยังไม่มีงานพิมพ์") {
            List(plug.jobs) { job in
                jobRow(job)
            }
        }
        // Measured around the list, not inside a row, so the paper's size cannot feed back into the list.
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { paperScale = ReceiptPreview.scale(fitting: $0) }

        HStack {
            Spacer()
            Button("ล้างรายการ") { plug.clearJobs() }
                .disabled(plug.jobs.isEmpty)
        }
    }

    private func jobRow(_ job: PrintJob) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("งานที่ \(job.number)").fontWeight(.semibold)
                Text(job.date, format: .dateTime.hour().minute().second()).foregroundStyle(.secondary)
                Spacer()
                Button("พิมพ์ซ้ำ", systemImage: "printer") { plug.printAgain(job.id, on: queue) }
                    .labelStyle(.iconOnly)
                    .help(queue.isEmpty ? "เลือกเครื่องพิมพ์ที่ปลายทางก่อน" : "พิมพ์ซ้ำที่ \(queue)")
                    .disabled(queue.isEmpty)
            }
            Text(deliveryText(job)).font(.caption).foregroundStyle(deliveryColor(job))
            ReceiptPreview(blocks: job.blocks, scale: paperScale)
                .frame(maxWidth: .infinity)
        }
    }

    private func deliveryText(_ job: PrintJob) -> String {
        switch job.delivery {
        case .keptOnly: "เก็บไว้ \(job.data.count) byte"
        case .sending(let queue): "กำลังส่งไป \(queue)…"
        case .queued(let queue): "ส่งเข้าคิว \(queue) แล้ว"
        case .failed(let reason): "ส่งไม่ได้: \(reason)"
        }
    }

    private func deliveryColor(_ job: PrintJob) -> Color {
        if case .failed = job.delivery {
            return .red
        }
        return .secondary
    }

    private func loadQueues() async {
        do {
            queues = try await MacPrinters.queues()
            queuesProblem = nil
        } catch {
            queuesProblem = "อ่านรายชื่อเครื่องพิมพ์ของ Mac ไม่ได้: \(error.localizedDescription)"
        }
    }
}

/// The paper of one job, drawn as an 80 mm roll: black on white, whatever the look of the app. One point is
/// two printer dots at full size. Everything on the paper shrinks together, so lines never break differently.
struct ReceiptPreview: View {
    private static let paperWidth: CGFloat = 320 // 80 mm at 8 dots per mm.
    private static let printWidth: CGFloat = 288 // The 576 dots that the head can reach.
    private static let columnWidth: CGFloat = 6 // The printer's normal letters are 12 dots wide: 48 in a line.
    private static let lineHeight: CGFloat = 15 // The printer's normal line spacing of 30 dots.
    private static let roomAroundPaper: CGFloat = 32 // The list's margins and its scroll bar.
    /// How wide the Mac draws one letter of its fixed width font, for each point of font size.
    private static let letterShare = ("0" as NSString).size(
        withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 100, weight: .regular)]).width / 100

    let blocks: [ReceiptBlock]
    let scale: CGFloat

    static func scale(fitting width: CGFloat) -> CGFloat {
        min(max((width - roomAroundPaper) / paperWidth, 0.1), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text):
                    line(text)
                case .image(let widthBytes, let height, let bits):
                    picture(widthBytes: widthBytes, height: height, bits: bits)
                case .cut:
                    Divider().padding(.vertical, 4)
                }
            }
        }
        .frame(width: Self.printWidth * scale, alignment: .leading)
        .foregroundStyle(.black)
        .padding(.horizontal, (Self.paperWidth - Self.printWidth) / 2 * scale)
        .padding(.vertical, 8)
        .background(.white)
    }

    private func line(_ text: String) -> some View {
        // Slightly under, so that rounding never breaks a full line of 48 letters.
        let fontSize = Self.columnWidth / Self.letterShare * scale * 0.99
        return Text(text.isEmpty ? " " : text)
            .font(.system(size: fontSize, design: .monospaced))
            .frame(minHeight: Self.lineHeight * scale, alignment: .leading)
    }

    @ViewBuilder
    private func picture(widthBytes: Int, height: Int, bits: Data) -> some View {
        if let image = Self.image(widthBytes: widthBytes, height: height, bits: bits) {
            let dots = CGFloat(widthBytes * 8)
            let width = min(dots / 2, Self.printWidth) * scale
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: width, height: width * CGFloat(height) / dots)
        }
    }
    private static func image(widthBytes: Int, height: Int, bits: Data) -> CGImage? {
        guard let provider = CGDataProvider(data: bits as CFData) else {
            return nil
        }
        return CGImage(
            width: widthBytes * 8, height: height, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: widthBytes,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
            decode: [1, 0], // 1 is black on a receipt.
            shouldInterpolate: true, intent: .defaultIntent)
    }
}
