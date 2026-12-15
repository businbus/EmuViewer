import SwiftUI

/// Which form to open: a new device, or the device with this id.
struct DeviceFormRequest: Codable, Hashable {
    let deviceID: String? // Nil means a new device.
}

/// The window around the add and edit form. It loads what the form needs, then shows it.
struct DeviceFormWindow: View {
    let request: DeviceFormRequest

    @Environment(\.dismiss) private var dismiss
    @State private var mode: DeviceFormView.Mode?
    @State private var problem: String?
    @State private var cameras: [MacCamera] = []
    @State private var androids: [InstalledAndroid] = []
    @State private var isShowingNotice = false

    var body: some View {
        content
            .navigationTitle(request.deviceID == nil ? "เพิ่มอุปกรณ์" : "แก้ไขอุปกรณ์")
            .task { await load() }
            .alert("ยังไม่ได้บันทึกจริง", isPresented: $isShowingNotice) {
                Button("ตกลง") { dismiss() }
            } message: {
                Text("รอบนี้ให้ดูหน้าตาก่อน ยังไม่มีอะไรถูกเขียนลงเครื่อง และยังไม่มี emulator ไหนถูกเปลี่ยน")
            }
    }

    @ViewBuilder
    private var content: some View {
        if let problem {
            ContentUnavailableView("เปิดหน้าต่างนี้ไม่ได้", systemImage: "exclamationmark.triangle", description: Text(problem))
                .frame(width: DeviceFormView.width, height: windowHeight)
        } else if let mode {
            DeviceFormView(
                mode: mode, cameras: cameras, androids: androids,
                onCancel: { dismiss() }, onSave: { isShowingNotice = true })
        } else {
            ProgressView()
                .frame(width: DeviceFormView.width, height: windowHeight)
        }
    }

    /// Every state has the same height as the form. The window is placed before the form is loaded,
    /// and a window that grows afterwards would run off the bottom of the screen.
    private var windowHeight: CGFloat {
        DeviceFormView.height(isAdding: request.deviceID == nil)
    }

    private func load() async {
        androids = InstalledAndroid.findAll()
        do {
            mode = try loadMode()
        } catch {
            problem = error.localizedDescription
            return
        }
        cameras = await MacCamera.findAll()
    }

    private func loadMode() throws -> DeviceFormView.Mode {
        guard let deviceID = request.deviceID else {
            return .add
        }
        let devices = try VirtualDevice.findAll()
        guard let device = devices.first(where: { $0.id == deviceID }) else {
            throw AppError("ไม่เจอ emulator ชื่อ \(deviceID)")
        }
        return .edit(device, try device.readDetails())
    }
}
