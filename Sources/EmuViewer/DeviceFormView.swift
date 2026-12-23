import SwiftUI

/// The sizes Android Studio offers when making a new emulator.
enum ScreenPreset: CaseIterable, Identifiable {
    case phone, smallPhone, tablet, custom

    var id: Self { self }

    var name: String {
        switch self {
        case .phone: "โทรศัพท์ (1080×2400, 420 dpi)"
        case .smallPhone: "โทรศัพท์เล็ก (720×1280, 320 dpi)"
        case .tablet: "Tablet (2560×1600, 320 dpi)"
        case .custom: "กำหนดเอง"
        }
    }

    /// Nil for a size that the user types.
    var size: (width: Int, height: Int, dpi: Int)? {
        switch self {
        case .phone: (1080, 2400, 420)
        case .smallPhone: (720, 1280, 320)
        case .tablet: (2560, 1600, 320)
        case .custom: nil
        }
    }

    static func matching(width: Int, height: Int, dpi: Int) -> ScreenPreset {
        for preset in allCases {
            if let size = preset.size, size.width == width, size.height == height, size.dpi == dpi {
                return preset
            }
        }
        return .custom
    }
}

/// The form for adding a device or editing one. It collects the values and hands them to `onSave`.
struct DeviceFormView: View {
    enum Mode {
        case add
        case edit(VirtualDevice, DeviceDetails)
    }

    static let width: CGFloat = 480

    /// Tall enough to show every section without scrolling. The add form has two more rows.
    static func height(isAdding: Bool) -> CGFloat {
        isAdding ? 969 : 859
    }

    let mode: Mode
    let cameras: [MacCamera]
    let androids: [InstalledAndroid]
    /// The Android that was just installed, which the picker should switch to.
    let preferredAndroidID: String?
    let onInstallMore: () -> Void
    let onCancel: () -> Void
    let onSave: (DeviceSettings) -> Void

    @State private var name: String
    @State private var preset: ScreenPreset
    @State private var width: Int
    @State private var height: Int
    @State private var dpi: Int
    @State private var refreshRate: Int
    @State private var ramGB: Int
    @State private var cpuCores: Int
    @State private var storageGB: Int
    @State private var androidID: String
    @State private var frontCamera: String
    @State private var backCamera: String

    init(
        mode: Mode, cameras: [MacCamera], androids: [InstalledAndroid], preferredAndroidID: String?,
        onInstallMore: @escaping () -> Void, onCancel: @escaping () -> Void, onSave: @escaping (DeviceSettings) -> Void
    ) {
        self.mode = mode
        self.cameras = cameras
        self.androids = androids
        self.preferredAndroidID = preferredAndroidID
        self.onInstallMore = onInstallMore
        self.onCancel = onCancel
        self.onSave = onSave

        switch mode {
        case .add:
            let phone = ScreenPreset.phone.size ?? (1080, 2400, 420)
            _name = State(initialValue: "")
            _preset = State(initialValue: .phone)
            _width = State(initialValue: phone.0)
            _height = State(initialValue: phone.1)
            _dpi = State(initialValue: phone.2)
            _refreshRate = State(initialValue: DeviceSettings.defaultRefreshRate)
            _ramGB = State(initialValue: 4)
            _cpuCores = State(initialValue: 4)
            _storageGB = State(initialValue: 6)
            _androidID = State(initialValue: androids.first?.id ?? "")
            _frontCamera = State(initialValue: "emulated")
            _backCamera = State(initialValue: "emulated")
        case .edit(let device, let details):
            _name = State(initialValue: device.displayName)
            _preset = State(initialValue: .matching(width: device.screenWidth, height: device.screenHeight, dpi: details.densityDPI))
            _width = State(initialValue: device.screenWidth)
            _height = State(initialValue: device.screenHeight)
            _dpi = State(initialValue: details.densityDPI)
            _refreshRate = State(initialValue: details.refreshRate)
            _ramGB = State(initialValue: details.ramGB)
            _cpuCores = State(initialValue: details.cpuCores)
            _storageGB = State(initialValue: details.storageGB)
            _androidID = State(initialValue: "")
            _frontCamera = State(initialValue: details.frontCamera)
            _backCamera = State(initialValue: details.backCamera)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                deviceSection
                screenSection
                resourceSection
                cameraSection
            }
            .formStyle(.grouped)
            Divider()
            buttons
        }
        // Flexible limits make the sheet resizable: it opens at the ideal size and the user can drag it larger.
        .frame(minWidth: Self.width, idealWidth: Self.width, maxWidth: .infinity,
               minHeight: 440, idealHeight: formHeight, maxHeight: .infinity)
        .onChange(of: preferredAndroidID) {
            // An Android was installed while the form was open: pick it, and keep everything else as it is.
            if isAdding, let preferredAndroidID, androids.contains(where: { $0.id == preferredAndroidID }) {
                androidID = preferredAndroidID
            }
        }
    }

    // MARK: Sections

    private var deviceSection: some View {
        Section {
            TextField("ชื่อ", text: $name)
                .multilineTextAlignment(.trailing)
            androidRow
        } header: {
            Text("อุปกรณ์")
        } footer: {
            if !isAdding {
                Text("Android และพื้นที่เก็บข้อมูลเปลี่ยนไม่ได้หลังสร้างเครื่อง")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private static let lockedReason = "เปลี่ยนไม่ได้หลังสร้างเครื่อง เพราะข้อมูลในเครื่องผูกกับค่านี้"

    @ViewBuilder
    private var androidRow: some View {
        switch mode {
        case .add:
            Picker("Android", selection: $androidID) {
                ForEach(androids) { android in
                    Text(android.label).tag(android.id)
                }
            }
            Button("ติดตั้งเพิ่ม…", action: onInstallMore)
                .help("ติดตั้ง Android เวอร์ชันอื่นจาก Google")
            if androids.first(where: { $0.id == androidID })?.hasGooglePlay == true {
                Text("มี Google Play ใช้เครื่องพิมพ์และ Arduino จำลองไม่ได้")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .edit(_, let details):
            LabeledContent("Android", value: AndroidRelease.name(api: details.androidAPI))
                .help(Self.lockedReason)
        }
    }

    private var screenSection: some View {
        Section("หน้าจอ") {
            if isAdding {
                Picker("ขนาดจอจาก", selection: $preset) {
                    ForEach(ScreenPreset.allCases) { preset in
                        Text(preset.name).tag(preset)
                    }
                }
            }
            numberField("กว้าง (px)", value: $width)
            numberField("สูง (px)", value: $height)
            numberField("dpi", value: $dpi)
            Picker("Refresh rate", selection: $refreshRate) {
                ForEach(choices(DeviceSettings.refreshRates, including: refreshRate), id: \.self) { Text("\($0) Hz").tag($0) }
            }
            LabeledContent("layout เห็นเป็น", value: ScreenLayout.description(width: width, height: height, dpi: dpi))
        }
        .onChange(of: preset) { applyPreset() }
        .onChange(of: width) { followTypedSize() }
        .onChange(of: height) { followTypedSize() }
        .onChange(of: dpi) { followTypedSize() }
    }

    private var resourceSection: some View {
        Section("ทรัพยากร") {
            Picker("RAM", selection: $ramGB) {
                ForEach(choices([1, 2, 3, 4, 6, 8], including: ramGB), id: \.self) { Text("\($0) GB").tag($0) }
            }
            Picker("CPU", selection: $cpuCores) {
                ForEach(choices([1, 2, 4, 6, 8], including: cpuCores), id: \.self) { Text("\($0) cores").tag($0) }
            }
            storageRow
        }
    }

    @ViewBuilder
    private var storageRow: some View {
        if isAdding {
            Picker("พื้นที่เก็บข้อมูล", selection: $storageGB) {
                ForEach(choices([2, 4, 6, 8, 16], including: storageGB), id: \.self) { Text("\($0) GB").tag($0) }
            }
        } else {
            LabeledContent("พื้นที่เก็บข้อมูล", value: "\(storageGB) GB") // Cannot change after the emulator is made.
                .help(Self.lockedReason)
        }
    }

    private var cameraSection: some View {
        Section("กล้อง") {
            cameraPicker("กล้องหน้า", selection: $frontCamera, allowsVirtualScene: false)
            cameraPicker("กล้องหลัง", selection: $backCamera, allowsVirtualScene: true)
        }
    }

    private var buttons: some View {
        HStack {
            Spacer()
            Button("ยกเลิก", role: .cancel, action: onCancel)
                .keyboardShortcut(.cancelAction)
            Button(isAdding ? "สร้าง" : "บันทึก") { onSave(collectedSettings) }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
        }
        .padding()
    }

    // MARK: Pieces

    private func numberField(_ title: String, value: Binding<Int>) -> some View {
        TextField(title, value: value, format: .number.grouping(.never))
            .multilineTextAlignment(.trailing)
    }

    private func cameraPicker(_ title: String, selection: Binding<String>, allowsVirtualScene: Bool) -> some View {
        let options = CameraOption.options(cameras: cameras, current: selection.wrappedValue, allowsVirtualScene: allowsVirtualScene)
        return Picker(title, selection: selection) {
            ForEach(options) { option in
                Text(option.name).tag(option.value)
            }
        }
    }

    /// The usual choices, plus the value that is set now if it is not one of them.
    private func choices(_ usual: [Int], including current: Int) -> [Int] {
        usual.contains(current) ? usual : (usual + [current]).sorted()
    }

    // MARK: Rules

    /// A sheet hangs from the list window, so it must not be taller than the screen. The form scrolls if it is cut.
    private var formHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return min(Self.height(isAdding: isAdding), screen - 160)
    }

    private var isAdding: Bool {
        if case .add = mode {
            return true
        }
        return false
    }

    private var isValid: Bool {
        let hasAndroid = !isAdding || !androidID.isEmpty
        return collectedSettings.problem == nil && hasAndroid
    }

    private var collectedSettings: DeviceSettings {
        DeviceSettings(
            displayName: name, width: width, height: height, dpi: dpi, refreshRate: refreshRate,
            ramMB: ramGB * 1024, cpuCores: cpuCores, frontCamera: frontCamera, backCamera: backCamera,
            androidImageID: androidID, storageGB: storageGB)
    }

    private func applyPreset() {
        guard let size = preset.size else {
            return // Intentional no-op: "custom" keeps the numbers that are typed.
        }
        width = size.width
        height = size.height
        dpi = size.dpi
    }

    /// Typing a size that is not a preset turns the choice into "custom".
    private func followTypedSize() {
        preset = .matching(width: width, height: height, dpi: dpi)
    }
}
