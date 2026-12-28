import AppKit

/// Small template artwork for the menu bar, drawn in points for every backing scale.
/// The three blocks sit inside the tray when tucked, and above it when expanded.
enum BrandDrawing {
    static let menuSize = NSSize(width: 18, height: 18)

    static func drawMenuSymbol(collapsed: Bool) {
        NSColor.black.setStroke()
        NSColor.black.setFill()
        let tray = NSBezierPath()
        tray.move(to: NSPoint(x: 2, y: 10))
        tray.line(to: NSPoint(x: 2, y: 5))
        tray.curve(to: NSPoint(x: 4, y: 3), controlPoint1: NSPoint(x: 2, y: 3.9), controlPoint2: NSPoint(x: 2.9, y: 3))
        tray.line(to: NSPoint(x: 14, y: 3))
        tray.curve(to: NSPoint(x: 16, y: 5), controlPoint1: NSPoint(x: 15.1, y: 3), controlPoint2: NSPoint(x: 16, y: 3.9))
        tray.line(to: NSPoint(x: 16, y: 10))
        tray.lineWidth = 1.8
        tray.lineCapStyle = .round
        tray.lineJoinStyle = .round
        tray.stroke()
        let blockY: CGFloat = collapsed ? 6 : 12
        for x: CGFloat in [3, 7.5, 12] {
            NSBezierPath(roundedRect: NSRect(x: x, y: blockY, width: 3, height: 3),
                         xRadius: 0.7, yRadius: 0.7).fill()
        }
    }

    static func menuSymbol(collapsed: Bool) -> NSImage {
        let image = NSImage(size: menuSize, flipped: false) { _ in
            drawMenuSymbol(collapsed: collapsed)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = collapsed ? L10n.t("展开收起的图标") : L10n.t("收起图标")
        return image
    }
}
