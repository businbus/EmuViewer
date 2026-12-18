import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Which emulator a Logcat window is for. It is what `openWindow(value:)` carries.
struct LogcatRequest: Codable, Hashable {
    let deviceID: String
    let title: String
}

/// The Logcat window of one emulator: a filter bar, the lines, and a bar of actions below.
struct LogcatView: View {
    private enum Column {
        static let gap: CGFloat = 12
        /// Where the rows start inside the list. The header uses it to line up with them.
        static let rowStart: CGFloat = 23
    }

    /// The width of each column for one font size. The font is monospaced, so a column of N characters is N times the
    /// width of one character. It is measured once for each redraw, not once for each cell.
    private struct ColumnWidths {
        let date: CGFloat // "12-18"
        let time: CGFloat // "21:26:11.748"
        let id: CGFloat
        let tag: CGFloat
        let level: CGFloat

        init(fontSize: Double) {
            let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            let oneCharacter = ("0" as NSString).size(withAttributes: [.font: font]).width
            func width(_ characters: Int) -> CGFloat {
                (CGFloat(characters) * oneCharacter).rounded(.up) + 2
            }
            date = width(5)
            time = width(12)
            id = width(5)
            tag = width(20)
            level = width(2)
        }
    }

    let request: LogcatRequest
    @State private var session = LogcatSession()
    @State private var selection = Set<LogcatEntry.ID>()
    @State private var followsNewLines = true
    /// Off at first: wrapped lines have different heights, and measuring them again for each new batch made the list
    /// stall for up to a second. The whole message is in the pane below the list.
    @AppStorage("logcatWrapsLines") private var wrapsLines = false
    /// Whether the list shows its last line. Kept up to date while the user scrolls.
    @State private var isAtBottom = true
    @State private var userIsScrolling = false
    private static let normalFont = 12.0
    private static let smallestFont = 9.0
    private static let largestFont = 28.0

    @AppStorage("logcatFontSize") private var fontSize = LogcatView.normalFont
    @AppStorage("logcatShowsLevel") private var showsLevel = true
    @AppStorage("logcatShowsDate") private var showsDate = false
    @AppStorage("logcatShowsTime") private var showsTime = true
    @AppStorage("logcatShowsPID") private var showsPID = true
    @AppStorage("logcatShowsTID") private var showsTID = false
    @AppStorage("logcatShowsTag") private var showsTag = true

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            Divider()
            columnHeader
            Divider()
            VSplitView {
                lines.frame(minHeight: 120)
                detail
            }
            Divider()
            actionBar
        }
        .navigationTitle("Logcat – \(request.title)")
        .frame(minWidth: 640, minHeight: 320)
        .task { session.start(deviceID: request.deviceID) }
        .onDisappear { session.stop() }
    }

    // MARK: Filter bar

    private var filterBar: some View {
        HStack(spacing: 8) {
            levelMenu
            appMenu
            searchField
            Toggle("Regex", isOn: $session.filter.usesRegex)
            Toggle("แยกตัวพิมพ์ใหญ่/เล็ก", isOn: $session.filter.isCaseSensitive)
            settingsMenu
        }
        .toggleStyle(.checkbox)
        .padding(.horizontal, 12)
        .frame(height: 44)
    }

    private var levelMenu: some View {
        Menu("ระดับ: \(session.filter.minLevel.title) ขึ้นไป") {
            ForEach(LogcatLevel.allCases) { level in
                Button {
                    session.filter.minLevel = level
                } label: {
                    if level == session.filter.minLevel {
                        Label(level.title, systemImage: "checkmark")
                    } else {
                        Text(level.title)
                    }
                }
            }
        }
        .fixedSize()
    }

    private var appMenu: some View {
        Menu("แอป: \(session.selectedPackage ?? "ทุกแอป")") {
            Button("ทุกแอป") { session.selectedPackage = nil }
            Divider()
            ForEach(session.packages, id: \.self) { package in
                Button(package) { session.selectedPackage = package }
            }
            Divider()
            Button("โหลดรายการ app ใหม่") { session.reloadPackages() }
        }
        .fixedSize()
    }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("ค้นหาใน message หรือ tag", text: $session.filter.text)
                .textFieldStyle(.roundedBorder)
            if let problem = session.filterProblem {
                Text(problem).font(.caption2).foregroundStyle(.red).lineLimit(1)
            }
        }
    }

    // MARK: Lines

    private var columnHeader: some View {
        let widths = ColumnWidths(fontSize: fontSize)
        return HStack(spacing: Column.gap) {
            if showsDate {
                Text("วันที่").frame(width: widths.date, alignment: .leading)
            }
            if showsTime {
                Text("เวลา").frame(width: widths.time, alignment: .leading)
            }
            if showsPID {
                Text("PID").frame(width: widths.id, alignment: .leading)
            }
            if showsTID {
                Text("TID").frame(width: widths.id, alignment: .leading)
            }
            if showsTag {
                Text("Tag").frame(width: widths.tag, alignment: .leading)
            }
            if showsLevel {
                Text("Lv").frame(width: widths.level, alignment: .leading)
            }
            Text("Message").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.leading, Column.rowStart)
        .padding(.trailing, 16)
        .frame(height: 24)
    }

    @ViewBuilder
    private var lines: some View {
        if session.visible.isEmpty {
            emptyState
        } else {
            let widths = ColumnWidths(fontSize: fontSize)
            ScrollViewReader { proxy in
                List(session.visible, selection: $selection) { line in
                    row(line, widths: widths)
                        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
                .environment(\.defaultMinListRowHeight, 20)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 30
                } action: { _, atBottom in
                    isAtBottom = atBottom
                }
                .onScrollPhaseChange { _, phase in
                    followUserScrolling(phase)
                }
                .onChange(of: session.visible.last?.id) { _, lastID in
                    guard followsNewLines, !userIsScrolling, let lastID else {
                        return // Intentional no-op: following is off, the user is scrolling, or the list is empty.
                    }
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    /// Scrolling by hand turns following off, so the list stops jumping away from what the user reads.
    /// Scrolling back down to the last line turns it on again, as in Android Studio.
    private func followUserScrolling(_ phase: ScrollPhase) {
        switch phase {
        case .tracking, .interacting, .decelerating:
            userIsScrolling = true
            followsNewLines = false
        case .idle:
            guard userIsScrolling else {
                return // Intentional no-op: the list moved because a new line came, not because of the user.
            }
            userIsScrolling = false
            followsNewLines = isAtBottom
        case .animating:
            break // The list scrolls by itself, for example to the new last line.
        @unknown default:
            break
        }
    }

    /// Time and PID are quiet, the tag and the message are normal text, and the color is on the level letter.
    /// Warn, Error and Assert also color the message, so a problem stands out in a long list.
    private func row(_ line: LogcatLine, widths: ColumnWidths) -> some View {
        let entry = line.entry
        return HStack(alignment: .firstTextBaseline, spacing: Column.gap) {
            if showsDate {
                cell(entry.date, width: widths.date).foregroundStyle(.secondary)
            }
            if showsTime {
                cell(entry.time, width: widths.time).foregroundStyle(.secondary)
            }
            if showsPID {
                cell(entry.pid == 0 ? "" : String(entry.pid), width: widths.id).foregroundStyle(.secondary)
            }
            if showsTID {
                cell(entry.tid == 0 ? "" : String(entry.tid), width: widths.id).foregroundStyle(.secondary)
            }
            if showsTag {
                cell(line.repeatsTag ? "" : entry.tag, width: widths.tag)
            }
            if showsLevel {
                levelBadge(entry.level, width: widths.level)
            }
            Text(entry.message)
                .foregroundStyle(messageColor(of: entry.level))
                .lineLimit(wrapsLines ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: fontSize, design: .monospaced))
        .lineSpacing(lineGap)
        .padding(.vertical, 3)
    }

    /// A column of one line. A tag longer than the column ends in "…".
    private func cell(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: width, alignment: .leading)
    }

    /// The level as a solid colored block, as in Android Studio, so the level is the first thing the eye finds.
    private func levelBadge(_ level: LogcatLevel, width: CGFloat) -> some View {
        Text(level.letter)
            .fontWeight(.bold)
            .foregroundStyle(.white)
            .frame(width: width)
            .background(level == .verbose ? Color.gray : color(of: level), in: RoundedRectangle(cornerRadius: 3))
    }

    /// The space between the lines of one message, so a long message that wraps stays easy to follow.
    private var lineGap: CGFloat { fontSize * 0.4 }

    private func messageColor(of level: LogcatLevel) -> Color {
        level >= .warn ? color(of: level) : .primary
    }

    /// The colors of Android Studio's logcat, in the system colors so they follow light and dark mode.
    private func color(of level: LogcatLevel) -> Color {
        switch level {
        case .verbose: .secondary
        case .debug: .blue
        case .info: .green
        case .warn: .orange
        case .error: .red
        case .assert: .purple
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        switch session.state {
        case .waitingForDevice:
            placeholder(title: "รอให้เครื่องเปิดเสร็จ", detail: "Logcat จะเริ่มเองเมื่อเครื่องพร้อม", showsProgress: true)
        case .failed(let message):
            placeholder(title: "ดู Logcat ไม่ได้", detail: message, showsProgress: false)
        case .ended:
            placeholder(title: "Logcat หยุดแล้ว", detail: "เครื่องอาจถูกปิด เปิดหน้าต่างนี้ใหม่เมื่อเปิดเครื่องอีกครั้ง", showsProgress: false)
        case .running:
            if session.totalCount == 0 {
                placeholder(title: "ยังไม่มี log", detail: "", showsProgress: true)
            } else {
                placeholder(title: "ไม่มีบรรทัดที่ตรงกับ filter", detail: "ลองลดระดับหรือล้างคำค้นหา", showsProgress: false)
            }
        }
    }

    private func placeholder(title: String, detail: String, showsProgress: Bool) -> some View {
        VStack(spacing: 8) {
            if showsProgress {
                ProgressView().controlSize(.small)
            }
            Text(title).fontWeight(.semibold)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: Detail of the chosen line

    /// The whole message of the one line that is chosen. JSON in it is laid out with every value shown.
    @ViewBuilder
    private var detail: some View {
        if selection.count == 1, let entry = session.visible.last(where: { selection.contains($0.id) })?.entry {
            ScrollView(.vertical) {
                Text(LogcatJSON.pretty(entry.message) ?? entry.message)
                    .font(.system(size: fontSize, design: .monospaced))
                    .lineSpacing(lineGap)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 220) // VSplitView starts a pane at its smallest size, so this is the height it opens at.
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    // MARK: Action bar

    private var actionBar: some View {
        HStack(spacing: 8) {
            Text("\(session.visible.count.formatted()) จาก \(session.totalCount.formatted()) บรรทัด")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Toggle("เลื่อนตามบรรทัดใหม่", isOn: $followsNewLines)
                .toggleStyle(.checkbox)
            Button(session.isPaused ? "ทำต่อ" : "หยุด") { session.isPaused.toggle() }
            Button("คัดลอก", action: copySelected)
                .disabled(selection.isEmpty)
            Button("บันทึกเป็น file…", action: saveToFile)
                .disabled(session.visible.isEmpty)
            Button("ล้าง") { session.clear(); selection = [] }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
    }

    /// How the list looks: columns, wrapping and the font size, in one place. The choices are kept for the next time.
    private var settingsMenu: some View {
        Menu {
            Section("คอลัมน์") {
                Toggle("ระดับ (ป้ายสี)", isOn: $showsLevel)
                Toggle("วันที่", isOn: $showsDate)
                Toggle("เวลา", isOn: $showsTime)
                Toggle("PID", isOn: $showsPID)
                Toggle("TID", isOn: $showsTID)
                Toggle("Tag", isOn: $showsTag)
            }
            Section("ข้อความ") {
                Toggle("ตัดบรรทัดยาว", isOn: $wrapsLines)
            }
            Section("ขนาดตัวอักษร \(Int(fontSize))") {
                Button("ใหญ่ขึ้น") { fontSize = min(fontSize + 1, Self.largestFont) }
                    .disabled(fontSize >= Self.largestFont)
                Button("เล็กลง") { fontSize = max(fontSize - 1, Self.smallestFont) }
                    .disabled(fontSize <= Self.smallestFont)
                Button("ขนาดปกติ") { fontSize = Self.normalFont }
                    .disabled(fontSize == Self.normalFont)
            }
        } label: {
            Image(systemName: "gearshape")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("ตั้งค่าการแสดงผล")
    }

    private func copySelected() {
        let chosen = session.visible.filter { selection.contains($0.id) }.map(\.entry)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.text(of: chosen), forType: .string)
    }

    /// Saves the lines that pass the filter now.
    private func saveToFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "logcat-\(request.title).txt"
        guard panel.runModal() == .OK, let url = panel.url else {
            return // Intentional no-op: the user cancelled.
        }
        do {
            try session.text(of: session.visible.map(\.entry)).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            let alert = NSAlert()
            alert.messageText = "บันทึก file ไม่ได้"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
