import Foundation
import IOKit
import os

/// Tells whether this MacBook's lid is closed (clamshell mode, working on an external display).
/// The built-in camera is still listed then but sends no pictures.
enum ClamshellState {
    private static let logger = Logger(subsystem: "local.emuviewer", category: "clamshell")

    /// False when the Mac has no lid (desktop Mac) or the state cannot be read.
    static func isLidClosed() -> Bool {
        let powerService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard powerService != IO_OBJECT_NULL else {
            logger.error("Could not read the power service, treating the lid as open")
            return false
        }
        defer { IOObjectRelease(powerService) }

        let value = IORegistryEntryCreateCFProperty(powerService, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        guard let state = value?.takeRetainedValue() as? Bool else {
            return false // Intentional: desktop Macs have no such property and no lid.
        }
        return state
    }
}
