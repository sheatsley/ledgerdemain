#if canImport(AppKit)
// Draws a placeholder app icon for the About window until a real icon exists.
import AppKit

enum AppIconArt {
    /// Returns the placeholder icon: a white `checklist` symbol on a dark
    /// charcoal rounded tile, laid out on Apple's 1024-point icon grid
    /// (824-point tile, 100-point margin) and scaled to `size` points.
    static func make(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let scale = rect.width / 1024

            // Charcoal tile
            let tile = NSRect(x: 100 * scale, y: 100 * scale, width: 824 * scale, height: 824 * scale)
            NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1).setFill()
            NSBezierPath(roundedRect: tile, xRadius: 185 * scale, yRadius: 185 * scale).fill()

            // White symbol centered on the tile
            let config = NSImage.SymbolConfiguration(pointSize: 360 * scale, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            if let symbol = NSImage(systemSymbolName: "checklist", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let origin = NSPoint(x: tile.midX - symbol.size.width / 2, y: tile.midY - symbol.size.height / 2)
                symbol.draw(in: NSRect(origin: origin, size: symbol.size))
            }
            return true
        }
    }
}
#endif
