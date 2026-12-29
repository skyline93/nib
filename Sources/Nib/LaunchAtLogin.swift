import Foundation
import ServiceManagement

/// Start Nib at login through the modern login-item API (macOS 13+).
enum LaunchAtLogin {

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns false when the system refuses — for example when Nib runs as
    /// a bare executable instead of an app bundle.
    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    // Registered but waiting for the user to allow it in
                    // System Settings → General → Login Items.
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}
