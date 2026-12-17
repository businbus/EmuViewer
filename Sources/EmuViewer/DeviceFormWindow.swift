import SwiftUI

/// Which form to open: a new device, or the device with this id.
struct DeviceFormRequest: Codable, Hashable {
    let deviceID: String? // Nil means a new device.
}

/// The window around the add and edit form. It loads what the form needs, then shows it.
struct DeviceFormWindow: View {
    let request: DeviceFormRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(DeviceCatalog.self) private var catalog
    @Environment(AndroidInstaller.self) private var installer
    @State private var mode: DeviceFormView.Mode?
    @State private var problem: String?
    @State private var cameras: [MacCamera] = []
    @State private var androids: [InstalledAndroid] = []
    @State private var preferredAndroidID: String?
    @State private var saveProblem: String?
    @State private var installerSheet: ListSheet?

    var body: some View {
        content
            .navigationTitle(request.deviceID == nil ? "เพิ่มอุปกรณ์" : "แก้ไขอุปกรณ์")
            .task { await load() }
            .onChange(of: installer.completedCount) {
                androids = InstalledAndroid.findAll()
                preferredAndroidID = installer.lastInstalledImageID
            }
            .sheet(item: $installerSheet) { sheet in
                if sheet == .setup {
                    SetupView()
                } else {
                    InstallAndroidView()
                }
            }
            .alert("บันทึกไม่สำเร็จ", isPresented: isShowingSaveProblem) {
                Button("ตกลง") {}
            } message: {
                Text(saveProblem ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        if let problem {
            ContentUnavailableView("เปิดหน้าต่างนี้ไม่ได้", systemImage: "exclamationmark.triangle", description: Text(problem))
                .frame(width: DeviceFormView.width, height: windowHeight)
        } else if let mode {
            DeviceFormView(
                mode: mode, cameras: cameras, androids: androids, preferredAndroidID: preferredAndroidID,
                onInstallMore: { installerSheet = ListSheet.forInstalling },
                onCancel: { dismiss() }, onSave: save)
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

    private var isShowingSaveProblem: Binding<Bool> {
        Binding(get: { saveProblem != nil }, set: { if !$0 { saveProblem = nil } })
    }

    /// On an error the window stays open, so the values that were typed are not lost.
    private func save(_ settings: DeviceSettings) {
        do {
            try write(settings)
        } catch {
            saveProblem = error.localizedDescription
            return
        }
        dismiss()
    }

    private func write(_ settings: DeviceSettings) throws {
        guard let deviceID = request.deviceID else {
            let image = try chosenAndroid(settings.androidImageID)
            try catalog.create(settings, image: image)
            return
        }
        try catalog.update(id: deviceID, settings)
    }

    private func chosenAndroid(_ id: String) throws -> InstalledAndroid {
        guard let image = androids.first(where: { $0.id == id }) else {
            throw AppError("ยังไม่ได้เลือก Android")
        }
        return image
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
