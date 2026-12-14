import SwiftUI

/// The first window: choose which emulator to open.
struct DeviceListView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var devices: [VirtualDevice] = []
    @State private var selectedID: VirtualDevice.ID?
    @State private var problem: String?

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
        .frame(width: 420, height: 320)
        .onAppear(perform: load)
    }

    private var list: some View {
        List(devices, selection: $selectedID) { device in
            VStack(alignment: .leading) {
                Text(device.displayName)
                Text(verbatim: "\(device.screenWidth)×\(device.screenHeight)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .contextMenu(forSelectionType: VirtualDevice.ID.self) { _ in
            // Intentionally empty: this modifier is here for the double click below.
        } primaryAction: { _ in
            openSelected()
        }
    }

    private func load() {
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
        selectedID = devices.first?.id
        if let requestedID = LaunchOptions.deviceID {
            selectedID = requestedID
            openSelected()
        }
    }

    private func openSelected() {
        guard let device = devices.first(where: { $0.id == selectedID }) else {
            problem = "ไม่เจอ emulator ชื่อ \(selectedID ?? "")"
            return
        }
        openWindow(value: device)
        dismissWindow()
    }
}
