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
    // Membership alone cannot distinguish a new arrival from a shifted boundary.
    var pendingVisible: Set<String>

    init(visible: [String], hidden: [String], alwaysHidden: [String] = [], pendingVisible: Set<String> = []) {
        var seen = Set<String>()
        self.alwaysHidden = alwaysHidden.filter { !Self.controlIDs.contains($0) && seen.insert($0).inserted }
        self.hidden = hidden.filter { !Self.controlIDs.contains($0) && seen.insert($0).inserted }
        self.visible = visible.filter { ($0 == Self.toggleID || !Self.controlIDs.contains($0)) && seen.insert($0).inserted }
        self.pendingVisible = pendingVisible.intersection(self.visible).subtracting(Self.controlIDs)
    }

    static func initial(items: [MenuItem], divider: MenuItem, toggle: MenuItem,
                        saved: [String: [String]] = [:]) -> MenuGroups {
        let all = LayoutRules.ordered(items.filter { !controlIDs.contains($0.id) } + [toggle])
        let keys = uniqueKeys(all)
        let byKey = Dictionary(uniqueKeysWithValues: keys.map { ($0.value, $0.key) })
        var result = MenuGroups(visible: (saved["visible"] ?? []).compactMap { byKey[$0] },
                                hidden: (saved["hidden"] ?? []).compactMap { byKey[$0] },
                                alwaysHidden: (saved["alwaysHidden"] ?? []).compactMap { byKey[$0] })
        result.hidden.removeAll { id in id == toggleID || all.first(where: { $0.id == id })?.canHide == false }
        result.alwaysHidden.removeAll { id in all.first(where: { $0.id == id })?.canHide == false }
        let hidden = Set(result.hidden), always = Set(result.alwaysHidden)
        let recorded = Set((saved["visible"] ?? []) + (saved["hidden"] ?? []) + (saved["alwaysHidden"] ?? []))
        let pending = Set(saved["pendingVisible"] ?? [])
        let arrivals = all.filter { item in
            guard !controlIDs.contains(item.id), item.canHide, item.frame.midX < divider.frame.midX else { return false }
            guard let key = keys[item.id] else { return true }
            return !recorded.contains(key) || pending.contains(key)
        }.map(\.id)
        // Persist membership, not an instruction to replay yesterday's ordering.
        // Unmanaged items retain their native default position and start visible.
        return MenuGroups(visible: all.map(\.id).filter { !hidden.contains($0) && !always.contains($0) },
                          hidden: all.map(\.id).filter { hidden.contains($0) },
                          alwaysHidden: all.map(\.id).filter { always.contains($0) }, pendingVisible: Set(arrivals))
    }

    func includingNewItems(_ items: [MenuItem], divider: MenuItem, toggle: MenuItem,
                           saved: [String: [String]] = [:]) -> MenuGroups {
        var result = self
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
                if restored.pendingVisible.contains(item.id) { result.pendingVisible.insert(item.id) }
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
        result.pendingVisible.remove(source)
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

    /// New icons start visible even if macOS inserts them into a hidden region.
    /// A known visible member across the boundary needs partition repair instead.
    func visibleArrivals(in items: [MenuItem]) -> [ArrangementStep] {
        let ordered = LayoutRules.ordered(items)
        guard let divider = ordered.firstIndex(where: { $0.id == Self.dividerID }) else { return [] }
        return ordered[..<divider].reversed().filter {
            pendingVisible.contains($0.id) && $0.canHide
        }.map { ArrangementStep(sourceID: $0.id, placement: .after(Self.dividerID)) }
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
        let placed: Set<String>
        if let divider = ordered.firstIndex(of: Self.dividerID) { placed = Set(ordered.dropFirst(divider + 1)) }
        else { placed = [] }
        return MenuGroups(visible: aligned(visible), hidden: aligned(hidden), alwaysHidden: aligned(alwaysHidden),
                          pendingVisible: pendingVisible.subtracting(placed))
    }

    func saved(items: [MenuItem], preserving previous: [String: [String]] = [:]) -> [String: [String]] {
        let keys = Self.uniqueKeys(items)
        let pending = followingNativeOrder(items).pendingVisible
        var result = ["visible": visible.compactMap { keys[$0] }, "hidden": hidden.compactMap { keys[$0] },
                      "alwaysHidden": alwaysHidden.compactMap { keys[$0] },
                      "pendingVisible": visible.filter { pending.contains($0) }.compactMap { keys[$0] }]
        let present = Set(keys.values)
        for section in ["visible", "hidden", "alwaysHidden", "pendingVisible"] {
            let old = previous[section] ?? []
            for (index, key) in old.enumerated() where !present.contains(key) {
                let next = old.dropFirst(index + 1).first { result[section, default: []].contains($0) }
                if let next, let insertion = result[section, default: []].firstIndex(of: next) { result[section, default: []].insert(key, at: insertion) }
                else { result[section, default: []].append(key) }
            }
        }
        return result
    }

    private static func uniqueKeys(_ items: [MenuItem]) -> [String: String] {
        let pairs = items.compactMap { item -> (String, String)? in
            if item.id == toggleID { return (item.id, toggleID) }
            guard !controlIDs.contains(item.id) else { return nil }
            let namespace = item.bundleID.isEmpty ? item.window?.ownerBundleID ?? "" : item.bundleID
            guard !namespace.isEmpty,
                  let token = [item.axIdentifier, item.window?.title].compactMap({ $0 }).first(where: { !$0.isEmpty }) else { return nil }
            return (item.id, namespace + ":" + token)
        }
        let counts = Dictionary(grouping: pairs, by: { $0.1 }).mapValues(\.count)
        let idCounts = Dictionary(grouping: pairs, by: { $0.0 }).mapValues(\.count)
        return Dictionary(uniqueKeysWithValues: pairs.filter { counts[$0.1] == 1 && idCounts[$0.0] == 1 })
    }

}
