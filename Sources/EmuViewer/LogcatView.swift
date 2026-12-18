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
        /// How many characters each column holds. The width follows the font size.
        static let dateCharacters = 5 // "12-18"
        static let timeCharacters = 12 // "21:26:11.748"
        static let idCharacters = 5
        static let tagCharacters = 20
    }

    let request: LogcatRequest
    @State private var session = LogcatSession()
    @State private var selection = Set<LogcatEntry.ID>()
    @State private var followsNewLines = true
    @State private var wrapsLines = true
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
        HStack(spacing: Column.gap) {
            if showsDate {
                Text("วันที่").frame(width: width(Column.dateCharacters), alignment: .leading)
            }
            if showsTime {
                Text("เวลา").frame(width: width(Column.timeCharacters), alignment: .leading)
            }
            if showsPID {
                Text("PID").frame(width: width(Column.idCharacters), alignment: .leading)
            }
            if showsTID {
                Text("TID").frame(width: width(Column.idCharacters), alignment: .leading)
            }
            if showsTag {
                Text("Tag").frame(width: width(Column.tagCharacters), alignment: .leading)
            }
            if showsLevel {
                Text("Lv").frame(width: levelWidth, alignment: .leading)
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
            ScrollViewReader { proxy in
                List(rows, selection: $selection) { line in
                    row(line.entry, repeatsTag: !line.showsTag)
                        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
                .environment(\.defaultMinListRowHeight, 20)
                .onChange(of: session.visible.last?.id) { _, lastID in
                    guard followsNewLines, let lastID else {
                        return // Intentional no-op: the user turned following off, or the list is empty.
                    }
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    /// Time and PID are quiet, the tag and the message are normal text, and the color is on the level letter.
    /// Warn, Error and Assert also color the message, so a problem stands out in a long list.
    private func row(_ entry: LogcatEntry, repeatsTag: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Column.gap) {
            if showsDate {
                cell(entry.date, characters: Column.dateCharacters).foregroundStyle(.secondary)
            }
            if showsTime {
                cell(entry.time, characters: Column.timeCharacters).foregroundStyle(.secondary)
            }
            if showsPID {
                cell(entry.pid == 0 ? "" : String(entry.pid), characters: Column.idCharacters).foregroundStyle(.secondary)
            }
            if showsTID {
                cell(entry.tid == 0 ? "" : String(entry.tid), characters: Column.idCharacters).foregroundStyle(.secondary)
            }
            if showsTag {
                cell(repeatsTag ? "" : entry.tag, characters: Column.tagCharacters)
            }
            if showsLevel {
                levelBadge(entry.level)
            }
            Text(entry.message)
                .foregroundStyle(messageColor(of: entry.level))
                .lineLimit(wrapsLines ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: fontSize, design: .monospaced))
        .lineSpacing(lineGap)
        .padding(.vertical, 3)
        .help(entry.message)
    }

    /// A column of one line. A tag longer than the column ends in "…".
    private func cell(_ text: String, characters: Int) -> some View {
        Text(text)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: width(characters), alignment: .leading)
    }

    /// The font is monospaced, so a column of N characters is N times the width of one character, measured on the real font.
    private func width(_ characters: Int) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let oneCharacter = ("0" as NSString).size(withAttributes: [.font: font]).width
        return (CGFloat(characters) * oneCharacter).rounded(.up) + 2
    }

    private var levelWidth: CGFloat { width(2) }

    /// A tag that is the same as the line above is left out, as in Android Studio, so the eye finds where a tag changes.
    private struct Line: Identifiable {
        let entry: LogcatEntry
        let showsTag: Bool
        var id: LogcatEntry.ID { entry.id }
    }

    private var rows: [Line] {
        var previousTag: String?
        return session.visible.map { entry in
            defer { previousTag = entry.tag }
            return Line(entry: entry, showsTag: entry.tag != previousTag)
        }
    }

    /// The level as a solid colored block, as in Android Studio, so the level is the first thing the eye finds.
    private func levelBadge(_ level: LogcatLevel) -> some View {
        Text(level.letter)
            .fontWeight(.bold)
            .foregroundStyle(.white)
            .frame(width: levelWidth)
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
        if selection.count == 1, let entry = session.visible.first(where: { selection.contains($0.id) }) {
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
        let chosen = session.visible.filter { selection.contains($0.id) }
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
            try session.text(of: session.visible).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            let alert = NSAlert()
            alert.messageText = "บันทึก file ไม่ได้"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
