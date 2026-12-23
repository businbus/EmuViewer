import Foundation

/// Whether the window shows the device's picture as it is, or turned a quarter to the left. It only changes what
/// the window shows and where clicks land. The device itself is not told that it was turned.
enum ScreenRotation: Int, CaseIterable, Sendable {
    case none, left

    /// The turn that was last used for this device, so its window opens the same way again.
    static func saved(for deviceID: String, in defaults: UserDefaults = .standard) -> ScreenRotation {
        ScreenRotation(rawValue: defaults.integer(forKey: key(deviceID))) ?? .none
    }

    func save(for deviceID: String, in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key(deviceID))
    }

    private static func key(_ deviceID: String) -> String {
        "screenRotation.\(deviceID)"
    }

    var isSideways: Bool {
        self == .left
    }

    var toggled: ScreenRotation {
        self == .none ? .left : .none
    }

    /// The size of the picture as the window shows it.
    func shown(_ size: CGSize) -> CGSize {
        isSideways ? CGSize(width: size.height, height: size.width) : size
    }

    /// Which point of the device's picture is under this point of the window. Both go from 0 to 1,
    /// from the top left.
    func picturePoint(under point: CGPoint) -> CGPoint {
        switch self {
        case .none: point
        case .left: CGPoint(x: 1 - point.y, y: point.x)
        }
    }
}
