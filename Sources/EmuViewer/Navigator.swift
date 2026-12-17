import Foundation
import Observation

/// What the list window shows on top of itself. Only one thing at a time can be open, and while it is,
/// the window under it cannot be used, which is how a sheet works on a Mac.
enum ListSheet: Identifiable, Equatable {
    case form(DeviceFormRequest)
    case install
    case setup

    var id: String {
        switch self {
        case .form(let request): "form-\(request.deviceID ?? "new")"
        case .install: "install"
        case .setup: "setup"
        }
    }

    /// The first-run setup while tools are missing, the list of Androids otherwise.
    static var forInstalling: ListSheet {
        AndroidSDK.current.missingTools.isEmpty ? .install : .setup
    }
}

/// Lets the menu bar and the list window ask for the same sheet.
@MainActor
@Observable
final class Navigator {
    var sheet: ListSheet?
}
