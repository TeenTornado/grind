import Foundation
import OSLog
import ServiceManagement

/// Launch-at-login via `SMAppService.mainApp` (§2 — not a login-item plist).
public enum LaunchAtLogin {
    private static let log = Logger(subsystem: "com.grind", category: "launch")

    public static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    public static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            log.error("launch-at-login \(enabled ? "register" : "unregister") failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}
