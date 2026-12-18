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
        static let time: CGFloat = 100
        static let pid: CGFloat = 52
        static let tag: CGFloat = 140
        static let level: CGFloat = 28
    }

    let request: LogcatRequest
    @State private var session = LogcatSession()
    @State private var selection = Set<LogcatEntry.ID>()
    @State private var followsNewLines = true

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            Divider()
            columnHeader
            Divider()
            lines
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
        }
        .toggleStyle(.checkbox)
        .padding(.horizontal, 12)
        .frame(height: 44)
    }

    private var levelMenu: some View {
        Menu("ระดับ: \(session.filter.minLevel.title) ขึ้นไป") {
            Picker("ระดับ", selection: $session.filter.minLevel) {
                ForEach(LogcatLevel.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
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
        HStack(spacing: 0) {
            Text("เวลา").frame(width: Column.time, alignment: .leading)
            Text("PID").frame(width: Column.pid, alignment: .leading)
            Text("Tag").frame(width: Column.tag, alignment: .leading)
            Text("ระดับ").frame(width: Column.level, alignment: .leading)
            Text("Message").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .frame(height: 24)
    }

    @ViewBuilder
    private var lines: some View {
        if session.visible.isEmpty {
            emptyState
        } else {
            ScrollViewReader { proxy in
                List(session.visible, selection: $selection) { entry in
                    row(entry)
                        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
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

    private func row(_ entry: LogcatEntry) -> some View {
        HStack(spacing: 0) {
            Text(entry.time).frame(width: Column.time, alignment: .leading)
            Text(entry.pid == 0 ? "" : String(entry.pid)).frame(width: Column.pid, alignment: .leading)
            Text(entry.tag).frame(width: Column.tag, alignment: .leading)
            Text(entry.level.letter).fontWeight(.semibold).frame(width: Column.level, alignment: .leading)
            Text(entry.message).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(color(of: entry.level))
        .lineLimit(1)
        .help(entry.message)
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
