import AppKit
import SwiftUI

/// The top of an installer window: a symbol, a title and one line under it.
struct InstallerHeader: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 38))
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
            Text(title)
                .font(.title3.weight(.semibold))
            if let subtitle {
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// What an install looks like while it runs and after it ended: progress, the license, done, failed.
/// The setup window and the install window both show it, because the installer is the same.
struct InstallerStatusView: View {
    let installer: AndroidInstaller
    let onFinished: () -> Void
    @State private var hasAcceptedLicense = false

    var body: some View {
        VStack(spacing: 16) {
            switch installer.phase {
            case .idle:
                ProgressView()
            case .working:
                progress
            case .askingLicense(let text):
                license(text)
            case .done:
                done
            case .failed(let message):
                failed(message)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private var title: String {
        installer.job?.title ?? ""
    }

    private var progress: some View {
        VStack(spacing: 12) {
            InstallerHeader(symbol: "arrow.down.circle", tint: .accentColor, title: "กำลังติดตั้ง \(title)", subtitle: statusLine)
            if let percent = installer.percent, installer.stage != .preparing {
                ProgressView(value: Double(percent), total: 100)
                HStack {
                    Text("\(percent)%")
                    Spacer()
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
            stepLine
            HStack {
                Spacer()
                Button("ยกเลิกการติดตั้ง") { installer.cancel() }
            }
        }
    }

    /// "เตรียม › ดาวน์โหลด › แตกไฟล์" with the current step in bold.
    private var stepLine: some View {
        HStack(spacing: 6) {
            stepName("เตรียม", is: .preparing)
            Image(systemName: "chevron.right")
            stepName("ดาวน์โหลด", is: .downloading)
            Image(systemName: "chevron.right")
            stepName("แตกไฟล์", is: .unpacking)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func stepName(_ name: String, is stage: AndroidInstaller.Stage) -> some View {
        Text(name)
            .fontWeight(installer.stage == stage ? .semibold : .regular)
            .foregroundStyle(installer.stage == stage ? Color.primary : Color.secondary)
    }

    private var statusLine: String {
        let total = installer.job.map { $0.totalBytes > 0 ? " จาก \($0.totalBytes.megabytesText)" : "" } ?? ""
        switch installer.stage {
        case .preparing:
            return "กำลังเตรียม…"
        case .downloading:
            return "ดาวน์โหลดแล้ว \(installer.percent ?? 0)%\(total)"
        case .unpacking:
            return installer.percent.map { "กำลังแตกไฟล์ \($0)%" } ?? "กำลังแตกไฟล์…"
        }
    }

    private func license(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            InstallerHeader(symbol: "doc.text", tint: .accentColor, title: "เงื่อนไขของ Google", subtitle: "ต้องยอมรับก่อนติดตั้ง \(title)")
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: 240)
            .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            Toggle("อ่านแล้วและยอมรับเงื่อนไข", isOn: $hasAcceptedLicense)
            HStack {
                Spacer()
                Button("ไม่ยอมรับ") { installer.answerLicense(accepted: false) }
                Button("เริ่มติดตั้ง") { installer.answerLicense(accepted: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasAcceptedLicense)
            }
        }
    }

    private var done: some View {
        VStack(spacing: 12) {
            InstallerHeader(
                symbol: "checkmark.circle.fill", tint: .green, title: "ติดตั้ง \(title) เสร็จแล้ว",
                subtitle: installer.lastInstalledImageID == nil ? "ใช้งานได้เลย" : "เลือกเวอร์ชันนี้ตอนสร้างอุปกรณ์ได้เลย")
            Button("ตกลง") { close() }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 12) {
            InstallerHeader(
                symbol: "exclamationmark.triangle.fill", tint: .orange, title: "ติดตั้ง \(title) ไม่สำเร็จ", subtitle: message)
            HStack {
                Button("ปิด") { close() }
                Button("ลองใหม่") { installer.retry() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func close() {
        installer.finish()
        onFinished()
    }
}

/// The first window of a Mac that has no Android tools yet: what is missing, and a button to install it.
struct SetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AndroidInstaller.self) private var installer
    @State private var folder = AndroidSDK.current.folder
    @State private var catalog: RepositoryCatalog?
    @State private var catalogProblem: String?

    private var sdk: AndroidSDK { AndroidSDK(folder: folder) }
    private var missing: [SDKTool] { sdk.missingTools }

    var body: some View {
        Group {
            if installer.phase == .idle {
                setup
            } else {
                InstallerStatusView(installer: installer) { dismiss() }
            }
        }
        .task { await loadCatalog() }
        .interactiveDismissDisabled(installer.isBusy) // Esc must not hide a running install. Cancel it instead.
    }

    private var setup: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    InstallerHeader(
                        symbol: "shippingbox", tint: .accentColor, title: "ตั้งค่าครั้งแรก",
                        subtitle: missing.isEmpty ? "เจอเครื่องมือของ Google ครบแล้ว" : "EmuViewer ต้องใช้เครื่องมือของ Google \(missing.count) อย่าง")
                        .padding(.vertical, 6)
                }
                Section("เครื่องมือ") {
                    ForEach(SDKTool.allCases) { tool in
                        toolRow(tool)
                    }
                    if let catalogProblem {
                        Text("ดูขนาดจาก Google ไม่ได้: \(catalogProblem)")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("ติดตั้งไว้ที่") {
                    LabeledContent {
                        Button("เลือก…", action: chooseFolder)
                    } label: {
                        Text(abbreviated(folder))
                            .truncationMode(.middle)
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button(missing.isEmpty ? "เสร็จ" : "ไว้ทีหลัง") { dismiss() }
                Button(installTitle) { installer.installMissingTools(missing, catalog: catalog) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(missing.isEmpty)
            }
            .padding()
        }
        .frame(width: 480, height: 540)
    }

    private var installTitle: String {
        let bytes = missing.compactMap { catalog?.size(of: $0) }.reduce(0, +)
        return bytes > 0 ? "ติดตั้งทั้งหมด (\(bytes.megabytesText))" : "ติดตั้งทั้งหมด"
    }

    private func toolRow(_ tool: SDKTool) -> some View {
        let isThere = sdk.has(tool)
        return LabeledContent {
            Text(isThere ? "ติดตั้งแล้ว" : sizeText(of: tool))
                .foregroundStyle(.secondary)
        } label: {
            Label {
                Text(tool.title)
            } icon: {
                Image(systemName: isThere ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(isThere ? Color.green : Color.orange)
            }
        }
    }

    private func sizeText(of tool: SDKTool) -> String {
        catalog?.size(of: tool)?.megabytesText ?? "ไม่เจอ"
    }

    private func abbreviated(_ url: URL) -> String {
        url.path.replacing(NSHomeDirectory(), with: "~")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.message = "เลือกโฟลเดอร์ Android SDK หรือโฟลเดอร์ว่างที่จะติดตั้งลงไป"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let chosen = panel.url else {
            return // Intentional no-op: the user did not choose a folder.
        }
        AndroidSDK.remember(chosen)
        folder = chosen
    }

    private func loadCatalog() async {
        guard catalog == nil else {
            return
        }
        do {
            catalog = try await RepositoryCatalog.load()
            catalogProblem = nil
        } catch {
            catalogProblem = error.localizedDescription
        }
    }
}

/// The list of Androids to install, from Google's own list.
struct InstallAndroidView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AndroidInstaller.self) private var installer
    @State private var catalog: RepositoryCatalog?
    @State private var problem: String?
    @State private var withGooglePlay = false
    @State private var selectedID: String?
    @State private var installedImages = Set(InstalledAndroid.findAll().map(\.id))

    var body: some View {
        Group {
            if installer.phase == .idle {
                chooser
            } else {
                InstallerStatusView(installer: installer) { dismiss() }
            }
        }
        .task { await load() }
        .onChange(of: installer.completedCount) {
            installedImages = Set(InstalledAndroid.findAll().map(\.id))
        }
        .interactiveDismissDisabled(installer.isBusy)
    }

    private var chooser: some View {
        VStack(spacing: 0) {
            Text("ติดตั้ง Android") // A sheet has no title bar, so the title is a line of its own.
                .font(.headline)
                .padding(.top, 16)
            Picker("", selection: $withGooglePlay) {
                Text("ไม่มี Google Play").tag(false)
                Text("มี Google Play").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal)
            .padding(.vertical, 10)
            .onChange(of: withGooglePlay) { selectedID = nil }
            content
            Divider()
            HStack {
                Text(withGooglePlay ? "" : "ไม่มี Google Play ใช้ได้กับเครื่องพิมพ์และ Arduino จำลอง")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("ยกเลิก") { dismiss() }
                Button(installButtonTitle, action: installSelected)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedChoice == nil || isInstalled(selectedChoice))
            }
            .padding()
        }
        .frame(minWidth: 420, idealWidth: 480, maxWidth: .infinity, minHeight: 360, idealHeight: 480, maxHeight: .infinity)
    }

    private var installButtonTitle: String {
        guard let selectedChoice, !isInstalled(selectedChoice) else {
            return "ติดตั้ง…"
        }
        return "ติดตั้ง \(selectedChoice.name) (\(selectedChoice.sizeBytes.megabytesText))…"
    }

    @ViewBuilder
    private var content: some View {
        if let problem {
            ContentUnavailableView {
                Label("ดูรายการจาก Google ไม่ได้", systemImage: "wifi.exclamationmark")
            } description: {
                Text(problem)
            } actions: {
                Button("ลองใหม่") { Task { await load() } }
            }
        } else if catalog == nil {
            ProgressView("กำลังดูรายการจาก Google…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(choices, selection: $selectedID) { choice in
                HStack {
                    VStack(alignment: .leading) {
                        Text(choice.name).fontWeight(.semibold)
                        Text("API \(choice.api)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isInstalled(choice) {
                        Text("ติดตั้งแล้ว")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(choice.sizeBytes.megabytesText)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var choices: [AndroidChoice] {
        catalog?.androidChoices(googlePlay: withGooglePlay) ?? []
    }

    private var selectedChoice: AndroidChoice? {
        choices.first { $0.id == selectedID }
    }

    private func isInstalled(_ choice: AndroidChoice?) -> Bool {
        guard let choice else {
            return false
        }
        return installedImages.contains(choice.imageID)
    }

    private func installSelected() {
        guard let selectedChoice else {
            return // Intentional no-op: the button is disabled without a choice.
        }
        installer.install(selectedChoice)
    }

    private func load() async {
        problem = nil
        do {
            catalog = try await RepositoryCatalog.load()
        } catch {
            problem = error.localizedDescription
        }
    }
}
