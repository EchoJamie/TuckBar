import AppKit

struct AppDescriptor: Sendable {
    let pid: pid_t
    let name: String
    let bundleID: String
}

struct MenuItem: Identifiable, Sendable {
    let id: String
    let pid: pid_t
    let bundleID: String
    let appName: String
    let title: String
    var frame: CGRect // Quartz coordinates: origin at the top-left of the primary display.
    var axIdentifier: String? = nil
    var window: ItemWindow? = nil

    var capabilities: MenuItemCapabilities { SystemComponentPolicy.capabilities(for: self) }
    var canMove: Bool { capabilities.canMove }
    var canHide: Bool { !MenuGroups.controlIDs.contains(id) && capabilities.canHide }

    /// Only emitted for explicit arrangement diagnostics; no screen content.
    var arrangementDescription: String {
        "id=\(id) bundle=\(bundleID) ax=\(axIdentifier ?? "") window=\(window?.id ?? 0) " +
            "owner=\(window?.ownerPID ?? 0) token=\(window?.title ?? "") frame=\(frame)"
    }

}

enum MenuSection: String, CaseIterable {
    case visible, hidden, disabled
    var title: String {
        switch self { case .visible: return L10n.t("显示"); case .hidden: return L10n.t("收纳"); case .disabled: return L10n.t("完全隐藏") }
    }
    var placement: Placement { self == .disabled ? .before(MenuGroups.alwaysDividerID) : self == .hidden ? .before(MenuGroups.dividerID) : .after(MenuGroups.dividerID) }
}

enum Placement: Sendable {
    case before(String)
    case after(String)

    var targetID: String {
        switch self { case .before(let id), .after(let id): return id }
    }
}

enum LayoutRules {
    static func ordered(_ items: [MenuItem]) -> [MenuItem] {
        items.sorted { $0.frame.minX == $1.frame.minX ? $0.id < $1.id : $0.frame.minX < $1.frame.minX }
    }

    static func validate(source: MenuItem, target: MenuItem, display: CGRect, windowAddressed: Bool = false) -> String? {
        guard source.id != target.id else { return L10n.t("图标已经在这个位置。") }
        guard source.canMove else { return L10n.t("macOS 固定了这个组件的位置，无法移动。") }
        guard abs(source.frame.midY - target.frame.midY) < 4 else {
            return L10n.t("请把两个图标放在同一块屏幕的菜单栏后再调整。")
        }
        guard !windowAddressed || (source.window != nil && target.window != nil) else {
            return L10n.t("未能确认图标窗口，请刷新后重试。")
        }
        guard (windowAddressed && abs(source.frame.minY - display.minY) < 8) ||
                (display.contains(source.frame) && display.contains(target.frame)) else {
            return L10n.t("图标位于屏幕范围外。请先展开菜单栏，或暂时减少菜单栏图标后重试。")
        }
        return nil
    }

    static func section(of item: MenuItem, divider: MenuItem) -> MenuSection {
        item.frame.midX < divider.frame.midX ? .hidden : .visible
    }

    static func destinationSection(_ placement: Placement, items: [MenuItem], divider: MenuItem) -> MenuSection? {
        if placement.targetID == divider.id {
            switch placement { case .before: return .hidden; case .after: return .visible }
        }
        return items.first(where: { $0.id == placement.targetID }).map { section(of: $0, divider: divider) }
    }

    static func endpoint(target: MenuItem, placement: Placement) -> CGPoint {
        // Shared window edges can be hit-tested as the neighbouring item on
        // macOS 26. Stay just inside the intended half of the target window.
        let inset = min(1, target.frame.width / 4)
        switch placement {
        case .before: return CGPoint(x: target.frame.minX + inset, y: target.frame.midY)
        case .after: return CGPoint(x: target.frame.maxX - inset, y: target.frame.midY)
        }
    }

    /// WindowServer removes the source slot before resolving a drop. In a
    /// right-anchored bar, targets to its left gain the removed slot's width.
    /// During pickup the public/live window frames can still include that slot.
    static func nativeEndpoint(sourceFrame: CGRect, target: MenuItem, placement: Placement) -> CGPoint {
        var point = endpoint(target: target, placement: placement)
        if sourceFrame.minX >= target.frame.maxX - 0.5 { point.x += sourceFrame.width }
        return point
    }

    static func verified(sourceID: String, placement: Placement, items: [MenuItem]) -> Bool {
        let ids = ordered(items).map(\.id)
        guard let source = ids.firstIndex(of: sourceID), let target = ids.firstIndex(of: placement.targetID) else { return false }
        switch placement {
        case .before: return source + 1 == target
        case .after: return target + 1 == source
        }
    }
}
