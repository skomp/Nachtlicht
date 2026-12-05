import Foundation
import ServiceManagement

/// Registers or unregisters the main app as a login item via `SMAppService`.
public enum LaunchAtLogin {
    public enum Status: Sendable {
        case enabled, disabled, requiresApproval, unavailable
    }

    public static var status: Status {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .notRegistered: .disabled
        case .requiresApproval: .requiresApproval
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    public static func setEnabled(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
