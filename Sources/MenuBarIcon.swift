import Cocoa

enum MenuBarIcon {
    /// The app icon's motif at menu bar size: one window snapped to the left half (solid) and
    /// two quarter windows on the right (outlined). A template image, so macOS tints it to
    /// suit a light or dark menu bar.
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 16), flipped: false) { _ in
            NSColor.black.set()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 1.5, width: 8, height: 13), xRadius: 2.2, yRadius: 2.2).fill()
            for y in [8.6, 1.5] as [CGFloat] {
                let quarter = NSBezierPath(roundedRect: NSRect(x: 10.5, y: y, width: 7.5, height: 5.9).insetBy(dx: 0.65, dy: 0.65),
                                           xRadius: 1.6, yRadius: 1.6)
                quarter.lineWidth = 1.3
                quarter.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "WinHabit"
        return image
    }
}
