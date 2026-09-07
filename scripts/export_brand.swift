import AppKit

/// Deterministic size and typography exports. Menu symbols share the application's
/// vector drawing code; the generated master is preserved unmodified in Assets/Brand.
@main
struct ExportBrand {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else {
            fatalError("Usage: export-brand <master.png> <output-directory>")
        }
        let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        guard let logo = NSImage(contentsOfFile: CommandLine.arguments[1]) else { fatalError("Missing master artwork") }

        func write(_ name: String, size: NSSize, scale: Int = 2, draw: () -> Void) throws {
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                                pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                isPlanar: false, colorSpaceName: .deviceRGB,
                                                bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Cannot create export context") }
            bitmap.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            let transform = NSAffineTransform()
            transform.scale(by: CGFloat(scale))
            transform.concat()
            draw()
            NSGraphicsContext.restoreGraphicsState()
            guard let data = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot encode PNG") }
            try data.write(to: output.appendingPathComponent(name))
        }

        for scale in [1, 2] {
            let suffix = scale == 1 ? "" : "@2x"
            for tucked in [true, false] {
                try write("MenuBar-\(tucked ? "Tucked" : "Expanded")\(suffix).png", size: BrandDrawing.menuSize, scale: scale) {
                    BrandDrawing.drawMenuSymbol(collapsed: tucked)
                }
            }
        }

        func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) {
            (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color
            ])
        }
        for dark in [false, true] {
            try write("Logo-\(dark ? "Dark" : "Light").png", size: NSSize(width: 440, height: 140)) {
                logo.draw(in: NSRect(x: 0, y: 6, width: 128, height: 128))
                text("TuckBar", x: 148, y: 64, size: 43, color: dark ? .white : NSColor(calibratedWhite: 0.13, alpha: 1), weight: .semibold)
                text("收纳栏", x: 150, y: 31, size: 20, color: dark ? NSColor(calibratedWhite: 0.76, alpha: 1) : NSColor(calibratedWhite: 0.4, alpha: 1))
            }
        }

        try write("Preview.png", size: NSSize(width: 880, height: 420)) {
            NSColor(calibratedRed: 0.95, green: 0.97, blue: 0.97, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 880, height: 420).fill()
            logo.draw(in: NSRect(x: 46, y: 135, width: 230, height: 230))
            text("TuckBar", x: 312, y: 270, size: 48, color: NSColor(calibratedWhite: 0.12, alpha: 1), weight: .semibold)
            text("收纳栏", x: 315, y: 232, size: 23, color: .darkGray)
            text("图标收好，空间留白。", x: 315, y: 189, size: 18, color: .darkGray)
            for (index, tucked) in [true, false].enumerated() {
                let x = CGFloat(315 + index * 228)
                NSColor.white.setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 84, width: 204, height: 66), xRadius: 12, yRadius: 12).fill()
                BrandDrawing.menuSymbol(collapsed: tucked).draw(in: NSRect(x: x + 19, y: 108, width: 18, height: 18))
                text(tucked ? "收起状态" : "展开状态", x: x + 53, y: 110, size: 15, color: .darkGray)
            }
        }
        print("Brand logo and menu symbol exports written to \(output.path)")
    }
}
