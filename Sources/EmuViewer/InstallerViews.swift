import AppKit
import SwiftUI

/// Which window to open when the user wants to install an Android: the first-run setup while SDK tools are missing.
enum InstallerWindow {
    static var idForInstalling: String {
        AndroidSDK.current.missingTools.isEmpty ? "install-android" : "setup"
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
        VStack(alignment: .leading, spacing: 12) {
            Text("กำลังติดตั้ง \(title)")
                .font(.headline)
            if let percent = installer.percent, installer.stage != .preparing {
                ProgressView(value: Double(percent), total: 100)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
            Text(statusLine)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("ยกเลิกการติดตั้ง") { installer.cancel() }
            }
        }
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
            Text("เงื่อนไขของ Google")
                .font(.headline)
            Text("ต้องยอมรับก่อนติดตั้ง \(title)")
                .foregroundStyle(.secondary)
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: 240)
            .border(.separator)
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
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            Text("ติดตั้ง \(title) เสร็จแล้ว")
                .font(.headline)
            Text(installer.lastInstalledImageID == nil ? "ใช้งานได้เลย" : "เลือกเวอร์ชันนี้ตอนสร้างอุปกรณ์ได้เลย")
                .foregroundStyle(.secondary)
            Button("ตกลง") { close() }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text("ติดตั้ง \(title) ไม่สำเร็จ")
                .font(.headline)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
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
    }

    private var setup: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Text(missing.isEmpty ? "เจอเครื่องมือของ Google ครบแล้ว" : "ยังไม่เจอเครื่องมือ \(missing.count) อย่างของ Google ให้ EmuViewer ติดตั้งให้ได้")
                }
                Section("โฟลเดอร์ Android SDK") {
                    LabeledContent("ที่อยู่") {
                        HStack {
                            Text(abbreviated(folder))
                                .truncationMode(.middle)
                            Button("เลือก…", action: chooseFolder)
                        }
                    }
                }
                Section("เครื่องมือ") {
                    ForEach(SDKTool.allCases) { tool in
                        LabeledContent(tool.title, value: status(of: tool))
                    }
                    if let catalogProblem {
                        Text("ดูขนาดจาก Google ไม่ได้: \(catalogProblem)")
                            .foregroundStyle(.secondary)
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
        .frame(width: 480, height: 420)
    }

    private var installTitle: String {
        let bytes = missing.compactMap { catalog?.size(of: $0) }.reduce(0, +)
        return bytes > 0 ? "ติดตั้งที่ขาด (\(bytes.megabytesText))…" : "ติดตั้งที่ขาด…"
    }

    private func status(of tool: SDKTool) -> String {
        guard !sdk.has(tool) else {
            return "ติดตั้งแล้ว"
        }
        guard let size = catalog?.size(of: tool) else {
            return "ไม่เจอ"
        }
        return "ไม่เจอ (\(size.megabytesText))"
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
    }

    private var chooser: some View {
        VStack(spacing: 0) {
            Picker("", selection: $withGooglePlay) {
                Text("ไม่มี Google Play").tag(false)
                Text("มี Google Play").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding()
            .onChange(of: withGooglePlay) { selectedID = nil }
            content
            Divider()
            HStack {
                Spacer()
                Button("ยกเลิก") { dismiss() }
                Button("ติดตั้ง…", action: installSelected)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedChoice == nil || isInstalled(selectedChoice))
            }
            .padding()
        }
        .frame(width: 460, height: 460)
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
                    Text(isInstalled(choice) ? "ติดตั้งแล้ว" : choice.sizeBytes.megabytesText)
                        .foregroundStyle(.secondary)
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
