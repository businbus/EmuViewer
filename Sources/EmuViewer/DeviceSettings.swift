import Foundation

/// What the add and edit form collects. For a device that already exists the Android version and the
/// storage cannot change, so the form leaves those two out.
struct DeviceSettings: Equatable {
    var displayName: String
    var width: Int
    var height: Int
    var dpi: Int
    var refreshRate: Int // Hz
    var ramMB: Int
    var cpuCores: Int
    var frontCamera: String
    var backCamera: String
    /// Only used when making a device.
    var androidImageID: String = ""
    var storageGB: Int = 6

    /// The refresh rates the form offers. The emulator accepts others, but these are the ones that make sense.
    static let refreshRates = [30, 60, 90, 120]
    static let defaultRefreshRate = 60

    /// Whether the numbers are in a range that the emulator can start with.
    var problem: String? {
        if displayName.trimmingCharacters(in: .whitespaces).isEmpty {
            return "ต้องตั้งชื่อ"
        }
        if !(200...10_000).contains(width) || !(200...10_000).contains(height) {
            return "ขนาดจอต้องอยู่ระหว่าง 200 ถึง 10000 px"
        }
        if !(80...800).contains(dpi) {
            return "dpi ต้องอยู่ระหว่าง 80 ถึง 800"
        }
        return nil
    }
}
