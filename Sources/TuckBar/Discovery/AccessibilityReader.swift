import AppKit
import ApplicationServices

struct ScanResult: Sendable {
    let items: [MenuItem]
    let timedOutApps: Int
}

/// Reads each source application's extras bar, instead of treating Control Center's
/// window ownership on macOS 26 as the identity of every menu item.
final class AccessibilityReader: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.tuckbar.accessibility", qos: .userInitiated)

    func scan(apps: [AppDescriptor]) async -> ScanResult {
        await withCheckedContinuation { continuation in
            queue.async {
                let windows = ItemWindow.readMenuBar()
                var items: [MenuItem] = []
                var timedOut = 0
                for app in apps {
                    let element = AXUIElementCreateApplication(app.pid)
                    AXUIElementSetMessagingTimeout(element, 0.15)
                    var rawBar: CFTypeRef?
                    let status = AXUIElementCopyAttributeValue(element, kAXExtrasMenuBarAttribute as CFString, &rawBar)
                    if status == .cannotComplete { timedOut += 1 }
                    guard status == .success, let rawBar, CFGetTypeID(rawBar) == AXUIElementGetTypeID() else { continue }
                    let bar = unsafeBitCast(rawBar, to: AXUIElement.self)
                    guard let children = Self.attribute(bar, kAXChildrenAttribute) as? [AXUIElement] else { continue }
                    for child in children {
                        guard let frame = Self.frame(child), frame.height > 0, frame.width > 0 else { continue }
                        let identifier = Self.attribute(child, kAXIdentifierAttribute) as? String
                        let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
                            .compactMap { Self.attribute(child, $0) as? String }
                            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        let token = identifier.flatMap { $0.isEmpty ? nil : $0 } ?? "ax-\(CFHash(child))"
                        var item = MenuItem(id: "\(app.pid):\(token)", pid: app.pid,
                                              bundleID: app.bundleID, appName: app.name,
                                              title: label ?? app.name, frame: frame, axIdentifier: identifier)
                        item.window = ItemWindow.match(item, in: windows)
                        if let window = item.window { item.frame = window.frame }
                        items.append(item)
                    }
                }
                continuation.resume(returning: ScanResult(items: MenuItemDiscovery.merge(items, windows: windows), timedOutApps: timedOut))
            }
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        guard let rawPoint = attribute(element, kAXPositionAttribute),
              let rawSize = attribute(element, kAXSizeAttribute),
              CFGetTypeID(rawPoint) == AXValueGetTypeID(), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        let pointValue = unsafeBitCast(rawPoint, to: AXValue.self)
        let sizeValue = unsafeBitCast(rawSize, to: AXValue.self)
        guard AXValueGetType(pointValue) == .cgPoint, AXValueGetType(sizeValue) == .cgSize else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(pointValue, .cgPoint, &point), AXValueGetValue(sizeValue, .cgSize, &size),
              point.x.isFinite, point.y.isFinite, size.width.isFinite, size.height.isFinite else { return nil }
        return CGRect(origin: point, size: size)
    }
}
