import Foundation

/// Membership is independent of the temporary physical position used for hiding.
struct MenuGroups: Equatable {
    static let toggleID = "tuckbar.toggle"
    static let dividerID = "tuckbar.divider"
    static let alwaysDividerID = "tuckbar.always-divider"
    static let controlIDs: Set<String> = [toggleID, dividerID, alwaysDividerID]
    var visible: [String]
    var hidden: [String]
    var alwaysHidden: [String]

    /// Empty separators have no placement constraint until their group gains a member.
    var unusedBoundaryIDs: Set<String> {
        Set([(hidden.isEmpty ? Self.dividerID : nil), (alwaysHidden.isEmpty ? Self.alwaysDividerID : nil)].compactMap { $0 })
    }

    init(visible: [String], hidden: [String], alwaysHidden: [String] = []) {
        var seen = Set<String>()
        self.alwaysHidden = alwaysHidden.filter { !Self.controlIDs.contains($0) && seen.insert($0).inserted }
        self.hidden = hidden.filter { !Self.controlIDs.contains($0) && seen.insert($0).inserted }
        self.visible = visible.filter { ($0 == Self.toggleID || !Self.controlIDs.contains($0)) && seen.insert($0).inserted }
    }

    static func initial(items: [MenuItem], divider: MenuItem, toggle: MenuItem,
                        saved: [String: [String]] = [:]) -> MenuGroups {
        let all = LayoutRules.ordered(items.filter { !controlIDs.contains($0.id) } + [toggle])
        let keys = restorationKeys(all, saved: saved)
        let always = items.first { $0.id == alwaysDividerID }
        let legacyArrivals = Set(saved["pendingVisible"] ?? [])
        let recorded = keys.compactMapValues { aliases in
            aliases.lazy.compactMap { key -> String? in
                guard !legacyArrivals.contains(key) else { return nil }
                return ["alwaysHidden", "hidden", "visible"].first { saved[$0, default: []].contains(key) }
            }.first
        }
        let alwaysActive = all.contains { $0.canHide && recorded[$0.id] == "alwaysHidden" }
        let hiddenActive = all.contains { $0.canHide && recorded[$0.id] == "hidden" }
        // Empty boundaries may sit among another group's members. An arrival
        // must not activate an empty region which would conceal those members.
        let canStartHidden = !all.contains { $0.canHide && recorded[$0.id] == "visible" && $0.frame.midX < divider.frame.midX }
        var result = MenuGroups(visible: [], hidden: [])
        for item in all {
            let section: String
            if !item.canHide { section = "visible" }
            else if let known = recorded[item.id] { section = known }
            else if alwaysActive, let always, item.frame.midX < always.frame.midX { section = "alwaysHidden" }
            else { section = (hiddenActive || canStartHidden) && item.frame.midX < divider.frame.midX ? "hidden" : "visible" }
            switch section {
            case "alwaysHidden": result.alwaysHidden.append(item.id)
            case "hidden": result.hidden.append(item.id)
            default: result.visible.append(item.id)
            }
        }
        return MenuGroups(visible: result.visible, hidden: result.hidden, alwaysHidden: result.alwaysHidden)
    }

    func includingNewItems(_ items: [MenuItem], divider: MenuItem, toggle: MenuItem,
                           saved: [String: [String]] = [:]) -> MenuGroups {
        let present = Set(items.map(\.id) + [toggle.id])
        // Offline ownership lives in persisted component keys, not stale PIDs.
        var result = MenuGroups(visible: visible.filter { present.contains($0) }, hidden: hidden.filter { present.contains($0) },
                                alwaysHidden: alwaysHidden.filter { present.contains($0) })
        var known = Set(result.visible + result.hidden + result.alwaysHidden)
        let restored = Self.initial(items: items, divider: divider, toggle: toggle, saved: saved)
        for item in LayoutRules.ordered(items.filter { !Self.controlIDs.contains($0.id) } + [toggle]) where known.insert(item.id).inserted {
            if restored.alwaysHidden.contains(item.id) {
                result.alwaysHidden.append(item.id)
            } else if restored.hidden.contains(item.id) {
                let next = restored.hidden.drop(while: { $0 != item.id }).dropFirst().first { result.hidden.contains($0) }
                if let next, let index = result.hidden.firstIndex(of: next) { result.hidden.insert(item.id, at: index) }
                else { result.hidden.append(item.id) }
            } else {
                // New system components retain their native side of the TuckBar anchor.
                let next = restored.visible.drop(while: { $0 != item.id }).dropFirst().first { result.visible.contains($0) }
                if let next, let index = result.visible.firstIndex(of: next) { result.visible.insert(item.id, at: index) }
                else { result.visible.append(item.id) }
            }
        }
        return result.followingNativeOrder(items.filter { $0.id != Self.toggleID } + [toggle])
    }

    func moving(_ source: String, to placement: Placement, section: MenuSection) -> MenuGroups? {
        guard (source != Self.toggleID || section == .visible),
              source == Self.toggleID || !Self.controlIDs.contains(source),
              (visible + hidden + alwaysHidden).contains(source), source != placement.targetID else { return nil }
        var result = self
        result.visible.removeAll { $0 == source }; result.hidden.removeAll { $0 == source }; result.alwaysHidden.removeAll { $0 == source }
        var destination = section == .disabled ? result.alwaysHidden : section == .hidden ? result.hidden : result.visible
        if placement.targetID == Self.dividerID || placement.targetID == Self.alwaysDividerID {
            // Dropping in the group background appends only the dragged member.
            if section == .visible, let anchor = destination.firstIndex(of: Self.toggleID) { destination.insert(source, at: anchor) }
            else { destination.append(source) }
        } else {
            guard let index = destination.firstIndex(of: placement.targetID) else { return nil }
            switch placement { case .before: destination.insert(source, at: index); case .after: destination.insert(source, at: index + 1) }
        }
        if section == .disabled { result.alwaysHidden = destination }
        else if section == .hidden { result.hidden = destination } else { result.visible = destination }
        return result
    }

    /// Native width-only switching keeps this physical order in both states.
    /// The button remains freely sortable among visible members.
    func nativeOrder(available: Set<String>) -> [String] {
        guard available.contains(Self.toggleID), available.contains(Self.dividerID) else { return [] }
        let prefix = alwaysHidden.filter { available.contains($0) } + (available.contains(Self.alwaysDividerID) ? [Self.alwaysDividerID] : [])
        return prefix + hidden.filter { available.contains($0) } + [Self.dividerID] + visible.filter { available.contains($0) }
    }

    /// Legacy planner covered by offline checks; not a current product constraint.
    /// Runtime switching and editing use nativeOrder.
    func order(collapsed: Bool, available: Set<String>) -> [String] {
        let visible = visible.filter { available.contains($0) }
        let hidden = hidden.filter { available.contains($0) }
        guard let anchor = visible.firstIndex(of: Self.toggleID) else { return [] }
        if collapsed && !hidden.isEmpty { return hidden + [Self.dividerID] + visible }
        return Array(visible[..<anchor]) + [Self.dividerID] + hidden + Array(visible[anchor...])
    }

    /// Keep membership and offline slots, but display the order actually read from macOS.
    func followingNativeOrder(_ items: [MenuItem]) -> MenuGroups {
        let ordered = LayoutRules.ordered(items).map(\.id)
        func aligned(_ original: [String]) -> [String] {
            let members = Set(original)
            let live = ordered.filter { members.contains($0) }
            let liveIDs = Set(live)
            var iterator = live.makeIterator()
            return original.map { liveIDs.contains($0) ? iterator.next()! : $0 }
        }
        return MenuGroups(visible: aligned(visible), hidden: aligned(hidden), alwaysHidden: aligned(alwaysHidden))
    }

    func saved(items: [MenuItem], preserving previous: [String: [String]] = [:]) -> [String: [String]] {
        let identities = Self.restorationKeys(items, saved: previous)
        let keys = identities.compactMapValues { $0.first }
        var result = ["visible": visible.compactMap { keys[$0] }, "hidden": hidden.compactMap { keys[$0] },
                      "alwaysHidden": alwaysHidden.compactMap { keys[$0] }]
        let present = Set(identities.values.flatMap { $0 })
        for section in ["visible", "hidden", "alwaysHidden"] {
            let old = previous[section] ?? []
            for (index, key) in old.enumerated() where !present.contains(key) {
                let next = old.dropFirst(index + 1).first { result[section, default: []].contains($0) }
                if let next, let insertion = result[section, default: []].firstIndex(of: next) { result[section, default: []].insert(key, at: insertion) }
                else { result[section, default: []].append(key) }
            }
        }
        // Read-only migration marker for old arrivals still offline. No new
        // placement tasks are created; consume it when that identity returns.
        let offlineArrivals = previous["pendingVisible", default: []].filter { !present.contains($0) }
        if !offlineArrivals.isEmpty { result["pendingVisible"] = offlineArrivals }
        return result
    }

    private static let hosts: Set<String> = ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.screencaptureui"]

    private static func uniqueKeys(_ items: [MenuItem]) -> [String: String] {
        let pairs = items.compactMap { item -> (String, String)? in
            if item.id == toggleID { return (item.id, toggleID) }
            guard !controlIDs.contains(item.id) else { return nil }
            let namespace = item.bundleID.isEmpty ? item.window?.ownerBundleID ?? "" : item.bundleID
            guard !namespace.isEmpty,
                  let token = [item.axIdentifier, item.window?.title].compactMap({ $0 }).first(where: { !$0.isEmpty }) else { return nil }
            if hosts.contains(namespace) {
                // A host naming another app is not that app's durable identity.
                if token.contains(".") && !token.hasPrefix("com.apple.menuextra.") && !token.hasPrefix(namespace + ".") { return nil }
                if (item.bundleID.isEmpty || namespace == "com.apple.controlcenter") &&
                    (token.hasPrefix("Item-") || token == "statusItem") { return nil }
            }
            return (item.id, namespace + ":" + token)
        }
        let counts = Dictionary(grouping: pairs, by: { $0.1 }).mapValues(\.count)
        let idCounts = Dictionary(grouping: pairs, by: { $0.0 }).mapValues(\.count)
        return Dictionary(uniqueKeysWithValues: pairs.filter { counts[$0.1] == 1 && idCounts[$0.0] == 1 })
    }

    private static func restorationKeys(_ items: [MenuItem], saved: [String: [String]]) -> [String: [String]] {
        let keys = uniqueKeys(items)
        let counts = Dictionary(grouping: items.filter { !controlIDs.contains($0.id) }, by: \.bundleID).mapValues(\.count)
        let recorded = Set(["visible", "hidden", "alwaysHidden"].flatMap { saved[$0, default: []] })
        var result = keys.mapValues { [$0] }
        for item in items {
            let namespace = item.bundleID
            guard !namespace.isEmpty, !hosts.contains(namespace), counts[namespace] == 1,
                  item.axIdentifier?.isEmpty == false, let key = keys[item.id] else { continue }
            let oldSource = namespace + ":" + namespace
            let precise = recorded.filter { $0.hasPrefix(namespace + ":") && $0 != oldSource }
            // An offline second icon makes a bundle-only alias ambiguous too.
            guard precise.isSubset(of: [key]) else { continue }
            var seen = Set<String>()
            result[item.id] = ([key, oldSource] + hosts.sorted().map { $0 + ":" + namespace }).filter { seen.insert($0).inserted }
        }
        return result
    }

}
