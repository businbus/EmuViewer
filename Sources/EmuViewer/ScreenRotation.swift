import Foundation

/// How far the window shows the device's picture turned, in quarter turns to the left. It only changes what
/// the window shows and where clicks land. The device itself is not told that it was turned.
enum ScreenRotation: Int, CaseIterable, Sendable {
    case none, left, upsideDown, right

    var isSideways: Bool {
        self == .left || self == .right
    }

    var turnedLeft: ScreenRotation {
        ScreenRotation(rawValue: (rawValue + 1) % Self.allCases.count) ?? .none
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
        case .upsideDown: CGPoint(x: 1 - point.x, y: 1 - point.y)
        case .right: CGPoint(x: point.y, y: 1 - point.x)
        }
    }
}
