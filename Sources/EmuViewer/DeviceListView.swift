import SwiftUI

/// One line of the list: an emulator, its settings and whether it is running.
struct DeviceRow: Identifiable {
    let device: VirtualDevice
    let details: DeviceDetails?
    let isRunning: Bool

    var id: VirtualDevice.ID { device.id }

    var summary: String {
        let size = "\(device.screenWidth)×\(device.screenHeight)"
        guard let details else {
            return size
        }
        return "\(size) · \(details.densityDPI) dpi · RAM \(details.ramGB) GB"
    }

    /// The small labels under the name: screen size, density and memory.
    var chips: [String] {
        let size = "\(device.screenWidth)×\(device.screenHeight)"
        guard let details else {
            return [size]
        }
        return [size, "\(details.densityDPI) dpi", "RAM \(details.ramGB) GB"]
    }

    /// One grey line under the name: the Android version when the name lacks it, then size, density and memory.
    var detailLine: String {
        let parts = (showsAndroidName ? [androidName] : []) + chips
        return parts.joined(separator: ", ")
    }

    /// The name often says the version already, as in "Huawei AGS6 (Android 10)". Then it is not said twice.
    var showsAndroidName: Bool {
        !androidName.isEmpty && !device.displayName.localizedCaseInsensitiveContains("Android")
    }

    var androidName: String {
        guard let details else {
            return ""
        }
        return AndroidRelease.name(api: details.androidAPI)
    }
}

/// The first window: the emulators of this Mac. Open one, or add, edit and delete.
struct DeviceListView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(DeviceCatalog.self) private var catalog
    @Environment(EmulatorFleet.self) private var fleet
    @Environment(AndroidInstaller.self) private var installer
    @Environment(Navigator.self) private var navigator
    @State private var rows: [DeviceRow] = []
    @State private var selectedID: VirtualDevice.ID?
    @State private var problem: String?
    @State private var askingToDelete: DeviceRow?
    @State private var notice: String?
    @FocusState private var isListFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let problem {
                ContentUnavailableView(
                    "เปิดรายการไม่ได้", systemImage: "exclamationmark.triangle", description: Text(problem))
            } else if rows.isEmpty {
                emptyState
            } else {
                list
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: 480, idealWidth: 560, maxWidth: .infinity, minHeight: 360, idealHeight: 520, maxHeight: .infinity)
        .sheet(item: sheetBinding) { sheet in sheetContent(sheet) }
        .toolbar { toolbarButtons }
        .alert("ลบอุปกรณ์นี้ไหม", isPresented: isAskingToDelete, presenting: askingToDelete) { _ in
            Button("ลบถาวร", role: .destructive) { confirmDelete() }
            Button("ยกเลิก", role: .cancel) {}
        } message: { row in
            // Short lines, because a long Thai line breaks in the middle of "กู้คืนไม่ได้".
            Text("“\(row.device.displayName)”\napp และข้อมูลในเครื่องจะหายถาวร\nกู้คืนไม่ได้")
        }
        .alert("ลบไม่สำเร็จ", isPresented: isShowingNotice) {
            Button("ตกลง") {}
        } message: {
            Text(notice ?? "")
        }
        .onAppear {
            load(opening: true)
            askForSetupOnce()
        }
        .task { await reloadWhenTheFolderChanges() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reload() }
        .onChange(of: catalog.changeCount) { reload() }
        .onChange(of: fleet.runningIDs) { reload() }
    }

    // MARK: Pieces

    private var emptyState: some View {
        ContentUnavailableView {
            Label("ยังไม่มีอุปกรณ์", systemImage: "iphone.slash")
        } description: {
            Text("สร้างเครื่องจำลองเครื่องแรกได้เลย")
        } actions: {
            Button("เพิ่มอุปกรณ์…") { navigator.sheet = .form(DeviceFormRequest(deviceID: nil)) }
                .buttonStyle(.borderedProminent)
        }
    }

    private var bottomBar: some View {
        HStack {
            Text(runningCountText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            if selectedRow?.isRunning == true {
                Button("ปิดเครื่อง", action: stopSelected)
                Button("แสดงหน้าต่าง", action: openSelected)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("เปิดแบบไม่มีหน้าต่าง", action: startSelectedWithoutWindow)
                    .disabled(selectedID == nil)
                Button("เปิด", action: openSelected)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedID == nil)
            }
        }
        .padding()
    }

    private var runningCountText: String {
        let count = rows.filter(\.isRunning).count
        return count == 0 ? "" : "เปิดอยู่ \(count) เครื่อง"
    }

    private var list: some View {
        List(rows, selection: $selectedID) { row in
            HStack(spacing: 12) {
                deviceIcon(for: row)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.device.displayName)
                        .fontWeight(.semibold)
                    Text(verbatim: row.detailLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusDot(isRunning: row.isRunning)
                Text(row.isRunning ? "เปิดอยู่" : "ปิดอยู่")
                    .font(.subheadline)
                    .foregroundStyle(row.isRunning ? .primary : .secondary)
            }
            .padding(.vertical, 6)
        }
        .listStyle(.plain)
        .focused($isListFocused)
        .onAppear { isListFocused = true } // A focused list draws the selected row in the system blue.
        .scrollContentBackground(.hidden)
        // One rounded card for all rows, inset from the window edge, as in the design.
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(16)
        .contextMenu(forSelectionType: VirtualDevice.ID.self) { ids in
            rowMenu(for: ids.first)
        } primaryAction: { _ in
            openSelected()
        }
    }

    /// The right click menu. Without a row under the pointer it offers what the toolbar offers.
    @ViewBuilder
    private func rowMenu(for id: VirtualDevice.ID?) -> some View {
        if let id, let row = rows.first(where: { $0.id == id }) {
            if row.isRunning {
                Button("แสดงหน้าต่าง") { choose(id); openSelected() }
                Button("ปิดเครื่อง") { choose(id); stopSelected() }
            } else {
                Button("เปิด") { choose(id); openSelected() }
                Button("เปิดแบบไม่มีหน้าต่าง") { choose(id); startSelectedWithoutWindow() }
            }
            Divider()
            Button("แก้ไข…") { choose(id); startEditing() }
                .disabled(row.isRunning)
            Button("ลบ…", role: .destructive) { choose(id); askingToDelete = row }
                .disabled(row.isRunning)
            if row.isRunning {
                Text("ปิดอุปกรณ์นี้ก่อน จึงจะแก้หรือลบได้")
            }
        } else {
            Button("เพิ่มอุปกรณ์…") { navigator.sheet = .form(DeviceFormRequest(deviceID: nil)) }
            Button("โหลดรายการใหม่", action: reload)
        }
    }

    private func choose(_ id: VirtualDevice.ID) {
        selectedID = id
    }

    private func statusDot(isRunning: Bool) -> some View {
        Circle()
            .fill(isRunning ? Color.green : Color.clear)
            .overlay(Circle().stroke(isRunning ? Color.green : Color.secondary, lineWidth: 1.5))
            .shadow(color: isRunning ? .green.opacity(0.7) : .clear, radius: 4)
            .frame(width: 9, height: 9)
    }

    /// A small phone, or a wider tablet when the screen is wider than it is tall.
    /// Dark body, grey edge, green edge while the emulator is running.
    private func deviceIcon(for row: DeviceRow) -> some View {
        let isRunning = row.isRunning
        let isWide = row.device.screenWidth > row.device.screenHeight
        return RoundedRectangle(cornerRadius: 7)
            .fill(Color.clear)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isRunning ? Color.green : Color.secondary, lineWidth: 1.5))
            .overlay {
                if isRunning {
                    Image(systemName: "play.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            }
            .frame(width: isWide ? 40 : 24, height: isWide ? 28 : 40)
            .frame(width: 40, height: 40)
    }


    @ToolbarContentBuilder
    private var toolbarButtons: some ToolbarContent {
        ToolbarItemGroup {
            Button("แก้ไข…", systemImage: "pencil", action: startEditing)
                .disabled(!canChangeSelected)
                .help(changeHelp(idle: "แก้ไขอุปกรณ์ที่เลือก"))
            Button("ลบ…", systemImage: "trash") { askingToDelete = selectedRow }
                .disabled(!canChangeSelected)
                .help(changeHelp(idle: "ลบอุปกรณ์ที่เลือก"))
            Button("เพิ่มอุปกรณ์…", systemImage: "plus") { navigator.sheet = .form(DeviceFormRequest(deviceID: nil)) }
                .help("เพิ่มอุปกรณ์ใหม่")
            Button("โหลดรายการใหม่", systemImage: "arrow.clockwise", action: reload)
                .keyboardShortcut("r")
                .help("โหลดรายการอุปกรณ์ใหม่ (⌘R)")
        }
    }

    // MARK: State

    private var selectedRow: DeviceRow? {
        rows.first { $0.id == selectedID }
    }

    /// A running emulator must not be edited or deleted.
    private var canChangeSelected: Bool {
        guard let selectedRow else {
            return false
        }
        return !selectedRow.isRunning
    }

    private func changeHelp(idle: String) -> String {
        guard let selectedRow, selectedRow.isRunning else {
            return idle
        }
        return "ปิดอุปกรณ์นี้ก่อน จึงจะแก้หรือลบได้"
    }

    private var isAskingToDelete: Binding<Bool> {
        Binding(get: { askingToDelete != nil }, set: { if !$0 { askingToDelete = nil } })
    }

    private var isShowingNotice: Binding<Bool> {
        Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
    }

    // MARK: Actions

    private func startEditing() {
        guard let selectedRow else {
            return // Intentional no-op: the button is disabled when nothing is selected.
        }
        navigator.sheet = .form(DeviceFormRequest(deviceID: selectedRow.id))
    }

    private func confirmDelete() {
        guard let row = askingToDelete else {
            return // Intentional no-op: the alert only has this button while a row is chosen.
        }
        do {
            try catalog.delete(id: row.id)
        } catch {
            notice = error.localizedDescription
        }
    }

    private func load(opening: Bool = true) {
        let devices: [VirtualDevice]
        do {
            devices = try VirtualDevice.findAll()
        } catch {
            problem = error.localizedDescription
            return
        }
        guard !devices.isEmpty else {
            rows = []
            selectedID = nil
            problem = nil // The empty list has its own page.
            return
        }
        problem = nil
        rows = makeRows(devices)
        selectedID = rows.first?.id
        if opening, let requestedID = LaunchOptions.deviceID {
            selectedID = requestedID
            openSelected()
        }
    }

    /// After a device was made, changed or deleted. It keeps the choice if that device is still there.
    private func reload() {
        let chosenID = selectedID
        load(opening: false)
        if rows.contains(where: { $0.id == chosenID }) {
            selectedID = chosenID
        }
    }

    private func makeRows(_ devices: [VirtualDevice]) -> [DeviceRow] {
        let runningIDs = fleet.runningIDs
        return devices.map { device in
            DeviceRow(device: device, details: try? device.readDetails(), isRunning: runningIDs.contains(device.id))
        }
    }

    /// A Mac without the Android tools gets the setup window once each time the app starts.
    private func askForSetupOnce() {
        guard !installer.hasAskedForSetup, !AndroidSDK.current.missingTools.isEmpty else {
            return
        }
        installer.hasAskedForSetup = true
        navigator.sheet = .setup
    }

    private func stopSelected() {
        guard let device = selectedRow?.device else {
            return // Intentional no-op: the button only shows for a chosen row.
        }
        Task { await fleet.stop(device) }
    }

    private func startSelectedWithoutWindow() {
        guard let device = selectedRow?.device else {
            return // Intentional no-op: the button is disabled when nothing is selected.
        }
        Task { await fleet.startWithoutWindow(device) }
    }

    private func openSelected() {
        guard let device = rows.first(where: { $0.id == selectedID })?.device else {
            problem = "ไม่เจอ emulator ชื่อ \(selectedID ?? "")"
            return
        }
        guard fleet.confirmStart(device) else {
            return // Intentional no-op: the user chose not to open another emulator.
        }
        openWindow(value: device) // The list stays open: the user may want to open another device.
    }

    // MARK: Sheets

    private var sheetBinding: Binding<ListSheet?> {
        Binding(get: { navigator.sheet }, set: { navigator.sheet = $0 })
    }

    @ViewBuilder
    private func sheetContent(_ sheet: ListSheet) -> some View {
        switch sheet {
        case .form(let request):
            DeviceFormWindow(request: request)
        case .install:
            InstallAndroidView()
        case .setup:
            SetupView()
        }
    }

    // MARK: Keeping the list current

    /// Devices made or deleted somewhere else (Android Studio, a terminal) show up within a few seconds.
    private func reloadWhenTheFolderChanges() async {
        var seen = Self.folderStamp()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let now = Self.folderStamp()
            if now != seen {
                seen = now
                reload()
            }
        }
    }

    private static func folderStamp() -> Date? {
        try? VirtualDevice.folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
