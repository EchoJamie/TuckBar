import AppKit

/// Shared wheel direction for both menu-bar previews.
@MainActor
class MenuBarScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        // Horizontal trackpad gestures keep the system's direction. A vertical
        // wheel navigates outward from the right-hand starting edge.
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
              let documentView, documentView.frame.width > contentSize.width else {
            super.scrollWheel(with: event); return
        }
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12)
        let maximum = max(0, documentView.frame.width - contentSize.width)
        let x = min(maximum, max(0, contentView.bounds.minX + delta))
        contentView.scroll(to: CGPoint(x: x, y: 0))
        reflectScrolledClipView(contentView)
    }
}
