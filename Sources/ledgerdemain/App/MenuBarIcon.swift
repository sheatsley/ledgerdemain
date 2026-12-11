#if canImport(AppKit)
// The menu bar icon. A placeholder until the icon design is chosen.
import AppKit

enum MenuBarIcon {
    /// Returns the menu bar icon as a template image, so macOS colors it like
    /// its own menu bar icons. Placeholder: the `checklist` SF Symbol.
    static func make() -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: "checklist", accessibilityDescription: AppInfo.current.name)?
            .withSymbolConfiguration(config) ?? NSImage(size: NSSize(width: 16, height: 16))
        image.isTemplate = true
        return image
    }
}
#endif
