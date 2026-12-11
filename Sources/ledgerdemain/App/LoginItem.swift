#if canImport(AppKit)
// Turns "Open at Login" on and off using macOS's login item service.
import ServiceManagement

enum LoginItem {
    /// True if the app is registered to open at login.
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Registers or unregisters the app as a login item (System Settings >
    /// General > Login Items). Throws if macOS refuses.
    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
#endif
