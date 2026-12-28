import AppKit
import SwiftUI

/// Shows the live image at its original size, extending left from the right edge.
struct MenuBarImageStrip: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ImageStripScrollView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        let view = NSImageView()
        view.imageScaling = .scaleNone
        view.imageAlignment = .alignRight
        view.setAccessibilityLabel(L10n.t("当前菜单栏预览"))
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let scroll = scroll as? ImageStripScrollView,
              let view = scroll.documentView as? NSImageView else { return }
        view.image = image
        scroll.alignImage()
    }
}

@MainActor
private final class ImageStripScrollView: MenuBarScrollView {
    private var hasLaidOut = false

    override func layout() {
        super.layout()
        alignImage()
    }

    func alignImage() {
        guard contentSize.width > 0, let view = documentView as? NSImageView,
              let image = view.image else { return }
        // Refreshes and resizes retain the user's distance from the right edge.
        let distanceFromRight = hasLaidOut ? max(0, view.frame.width - contentView.bounds.maxX) : 0
        let size = NSSize(width: max(contentSize.width, image.size.width), height: image.size.height)
        if view.frame.size != size { view.setFrameSize(size) }
        let maximum = max(0, size.width - contentSize.width)
        let origin = NSPoint(x: max(0, maximum - distanceFromRight), y: 0)
        if contentView.bounds.origin != origin {
            contentView.scroll(to: origin)
            reflectScrolledClipView(contentView)
        }
        hasLaidOut = true
    }
}
