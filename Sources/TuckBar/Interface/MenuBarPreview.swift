import AppKit
import ScreenCaptureKit
import Darwin

struct PreviewGeometry: Equatable {
    let bounds: CGRect
    let visibleIDs: [String]
    let unavailableCount: Int

    static func make(items: [MenuItem], controls: [MenuItem], display: CGRect, notch: CGRect?) -> PreviewGeometry? {
        let all = items + controls
        guard let anchor = controls.first, !display.isEmpty else { return nil }
        // Capture only the menu-bar band, never a whole screen or an application window.
        guard anchor.frame.height > 0, anchor.frame.height <= 64,
              abs(anchor.frame.minY - display.minY) < 8 else { return nil }
        let visible = LayoutRules.ordered(all.filter {
            display.contains($0.frame) && $0.frame.width > 0 && $0.frame.height > 0 &&
                $0.frame.height <= 64 && abs($0.frame.midY - anchor.frame.midY) < 4
        })
        guard let first = visible.first else { return nil }
        let union = visible.dropFirst().reduce(first.frame) { $0.union($1.frame) }.intersection(display)
        guard union.width > 0, union.height > 0, union.height <= 64 else { return nil }
        let interactive = items.filter { item in
            visible.contains(where: { $0.id == item.id }) && !(notch?.intersects(item.frame) ?? false)
        }
        return PreviewGeometry(bounds: union, visibleIDs: interactive.map(\.id), unavailableCount: items.count - interactive.count)
    }

    func localFrame(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX - bounds.minX, y: frame.minY - bounds.minY,
               width: frame.width, height: frame.height)
    }

    static func sameLayout(_ lhs: [MenuItem], _ rhs: [MenuItem]) -> Bool {
        let left = LayoutRules.ordered(lhs), right = LayoutRules.ordered(rhs)
        return left.count == right.count && zip(left, right).allSatisfy {
            $0.id == $1.id && $0.window?.id == $1.window?.id && abs($0.frame.minX - $1.frame.minX) < 0.5 &&
                abs($0.frame.minY - $1.frame.minY) < 0.5 &&
                abs($0.frame.width - $1.frame.width) < 0.5 && abs($0.frame.height - $1.frame.height) < 0.5
        }
    }

    /// In the section editor a target is an item identity, not an old screen coordinate.
    static func sameArrangement(_ lhs: [MenuItem], _ rhs: [MenuItem]) -> Bool {
        let left = LayoutRules.ordered(lhs), right = LayoutRules.ordered(rhs)
        return left.count == right.count && zip(left, right).allSatisfy { $0.id == $1.id && $0.window?.id == $1.window?.id }
    }
}

struct MenuBarPreview {
    let image: NSImage?
    let geometry: PreviewGeometry
    let items: [MenuItem]
    let controls: [MenuItem]
    let displayID: CGDirectDisplayID
    let capturedAt: Date
    var itemImages: [String: NSImage] = [:]
    var cachedIDs: Set<String> = []

    func validatedImage(for currentItems: [MenuItem], controls currentControls: [MenuItem]) -> NSImage? {
        guard PreviewGeometry.sameLayout(items + controls, currentItems + currentControls) else { return nil }
        return image
    }

    func icon(for item: MenuItem) -> NSImage? {
        if let captured = itemImages[item.id] { return captured }
        let visibleControl = controls.contains(where: { $0.id == item.id }) && geometry.bounds.contains(item.frame)
        guard geometry.visibleIDs.contains(item.id) || visibleControl,
              let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let local = geometry.localFrame(item.frame)
        let sx = CGFloat(cg.width) / geometry.bounds.width, sy = CGFloat(cg.height) / geometry.bounds.height
        let rect = CGRect(x: local.minX * sx, y: local.minY * sy, width: local.width * sx, height: local.height * sy).integral
        guard let cropped = cg.cropping(to: rect) else { return nil }
        return NSImage(cgImage: cropped, size: item.frame.size)
    }
}

enum PreviewFailure: LocalizedError {
    case permission, missingDisplay, unavailable
    var errorDescription: String? {
        switch self {
        case .permission: return "请先开启屏幕录制权限，以显示菜单栏的实际图标。"
        case .missingDisplay: return "当前显示器已变化，请重新刷新预览。"
        case .unavailable: return "菜单栏暂时不可见。请退出全屏或显示菜单栏后再刷新。"
        }
    }
}

@MainActor
enum MenuBarCapture {
    /// Only AX-confirmed menu-item windows reach this adapter. No desktop/app-window fallback.
    static func recoverIcons(for items: [MenuItem], shouldContinue: () -> Bool) async -> [String: NSImage] {
        var result: [String: NSImage] = [:]
        var missing: [MenuItem] = []
        for item in items {
            guard shouldContinue(), CGPreflightScreenCaptureAccess() else { return result }
            guard let window = item.window else { continue }
            if let image = LegacyItemCapture.image(window: window) {
                result[item.id] = NSImage(cgImage: image, size: item.frame.size)
            } else { missing.append(item) }
        }
        guard !missing.isEmpty, shouldContinue(), CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return result }
        for item in missing {
            guard shouldContinue(), CGPreflightScreenCaptureAccess() else { return result }
            guard let window = content.windows.first(where: { $0.windowID == item.window?.id }),
                  window.frame.height > 0, window.frame.height <= 64,
                  abs(window.frame.width - item.frame.width) <= 2 else { continue }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = max(1, Int(item.frame.width * 2))
            config.height = max(1, Int(item.frame.height * 2))
            config.showsCursor = false
            config.capturesAudio = false
            config.ignoreShadowsSingleWindow = true
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config), shouldContinue() {
                result[item.id] = NSImage(cgImage: image, size: item.frame.size)
            }
        }
        return result
    }

    static func image(in bounds: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else { throw PreviewFailure.permission }
        if #available(macOS 15.2, *) {
            return try await SCScreenshotManager.captureImage(in: bounds)
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else { throw PreviewFailure.missingDisplay }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        if #available(macOS 14.2, *) { filter.includeMenuBar = true }
        let config = SCStreamConfiguration()
        config.sourceRect = bounds.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let scale = CGFloat(display.width) / display.frame.width
        config.width = max(1, Int((bounds.width * scale).rounded()))
        config.height = max(1, Int((bounds.height * scale).rounded()))
        config.showsCursor = false
        config.capturesAudio = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

/// The legacy public CG window capture entry point can still capture offscreen menu extras.
/// Resolve it optionally: newer SDKs remove its declaration, and future systems may remove it.
private enum LegacyItemCapture {
    typealias Capture = @convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?
    private static let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)
    private static let capture: Capture? = {
        guard let handle, let symbol = dlsym(handle, "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: Capture.self)
    }()

    static func image(window: ItemWindow) -> CGImage? {
        guard window.frame.height > 0, window.frame.height <= 64,
              let image = capture?(.null, CGWindowListOption.optionIncludingWindow.rawValue, window.id,
                                    CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue(),
              image.height > 0, image.height <= 256, image.width > 0, image.width <= 16384 else { return nil }
        return image
    }
}
