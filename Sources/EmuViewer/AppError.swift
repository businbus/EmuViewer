import Foundation

/// An error with a message that can be shown to the user.
struct AppError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}
