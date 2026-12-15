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
        return "\(size), \(details.densityDPI) dpi, RAM \(details.ramGB) GB"
    }
}

/// The first window: the emulators of this Mac. Open one, or add, edit and delete.
struct DeviceListView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var rows: [DeviceRow] = []
    @State private var selectedID: VirtualDevice.ID?
    @State private var problem: String?
    @State private var askingToDelete: DeviceRow?
    @State private var notice: String?

    var body: some View {
        VStack(spacing: 0) {
            if let problem {
                ContentUnavailableView(
                    "เปิดรายการไม่ได้", systemImage: "exclamationmark.triangle", description: Text(problem))
            } else {
                list
            }
            Divider()
            HStack {
                Spacer()
                Button("เปิด", action: openSelected)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedID == nil)
            }
            .padding()
        }
        .frame(width: 560, height: 380)
        .toolbar { toolbarButtons }
        .alert(deleteTitle, isPresented: isAskingToDelete, presenting: askingToDelete) { _ in
            Button("ลบถาวร", role: .destructive) { confirmDelete() }
            Button("ยกเลิก", role: .cancel) {}
        } message: { _ in
            Text("app และข้อมูลในอุปกรณ์นี้จะหายถาวร กู้คืนไม่ได้")
        }
        .alert("ยังไม่ได้บันทึกจริง", isPresented: isShowingNotice) {
            Button("ตกลง") {}
        } message: {
            Text(notice ?? "")
        }
        .onAppear(perform: load)
    }

    // MARK: Pieces

    private var list: some View {
        List(rows, selection: $selectedID) { row in
            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text(row.device.displayName)
                        .fontWeight(.semibold)
                    Text(verbatim: row.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusDot(isRunning: row.isRunning)
                Text(row.isRunning ? "เปิดอยู่" : "ปิดอยู่")
                    .font(.subheadline)
            }
            .padding(.vertical, 4)
        }
        .contextMenu(forSelectionType: VirtualDevice.ID.self) { _ in
            // Intentionally empty: this modifier is here for the double click below.
        } primaryAction: { _ in
            openSelected()
        }
    }

    private func statusDot(isRunning: Bool) -> some View {
        Circle()
            .fill(isRunning ? Color.green : Color.clear)
            .overlay(Circle().stroke(isRunning ? Color.green : Color.secondary, lineWidth: 1.5))
            .frame(width: 8, height: 8)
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
            Button("เพิ่มอุปกรณ์…", systemImage: "plus") { openWindow(value: DeviceFormRequest(deviceID: nil)) }
                .help("เพิ่มอุปกรณ์ใหม่")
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

    private var deleteTitle: String {
        "ลบ “\(askingToDelete?.device.displayName ?? "")” ไหม"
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
        openWindow(value: DeviceFormRequest(deviceID: selectedRow.id))
    }

    private func confirmDelete() {
        notice = "ลบอุปกรณ์ ยังไม่ได้ทำจริง รอบนี้ให้ดูหน้าตาก่อน ยังไม่มี emulator ไหนถูกลบ"
    }

    private func load() {
        let devices: [VirtualDevice]
        do {
            devices = try VirtualDevice.findAll()
        } catch {
            problem = error.localizedDescription
            return
        }
        guard !devices.isEmpty else {
            problem = "ยังไม่มี emulator ในเครื่อง สร้างใน Device Manager ของ Android Studio ก่อน"
            return
        }
        rows = makeRows(devices)
        selectedID = rows.first?.id
        if let requestedID = LaunchOptions.deviceID {
            selectedID = requestedID
            openSelected()
        }
    }

    private func makeRows(_ devices: [VirtualDevice]) -> [DeviceRow] {
        let runningIDs = EmulatorProcess.runningDeviceIDs()
        return devices.map { device in
            DeviceRow(device: device, details: try? device.readDetails(), isRunning: runningIDs.contains(device.id))
        }
    }

    private func openSelected() {
        guard let device = rows.first(where: { $0.id == selectedID })?.device else {
            problem = "ไม่เจอ emulator ชื่อ \(selectedID ?? "")"
            return
        }
        openWindow(value: device)
        dismissWindow()
    }
}
