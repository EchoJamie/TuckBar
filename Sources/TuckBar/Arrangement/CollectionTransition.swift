import AppKit
import os

/// Only the region ending at TuckBar participates in a toggle. The native order
/// inside each group is authoritative; unrelated items to the right are excluded.
private struct CollectionRegion {
    let items: [MenuItem]
    let ids: [String]
    let divider: Int
    let anchor: Int
    let hidden: Set<String>

    init(groups: MenuGroups, actual: [MenuItem]) throws {
        items = LayoutRules.ordered(actual)
        ids = items.map(\.id)
        guard Set(ids).count == ids.count,
              let divider = ids.firstIndex(of: MenuGroups.dividerID),
              let anchor = ids.firstIndex(of: MenuGroups.toggleID), divider < anchor else {
            throw ArrangementFailure.changed
        }
        self.divider = divider; self.anchor = anchor
        hidden = Set(groups.hidden).intersection(ids)
        guard hidden.allSatisfy({ id in ids.firstIndex(of: id)! < anchor }),
              !hidden.contains(MenuGroups.dividerID), !hidden.contains(MenuGroups.toggleID) else {
            throw ArrangementFailure.changed
        }
        guard items.filter({ hidden.contains($0.id) }).allSatisfy({ $0.canHide && $0.canMove }) else { throw ArrangementFailure.fixed }
    }

    var participants: Set<String> { Set(ids[...anchor]) }

    func validate(groups: MenuGroups) throws {
        let known = Set(groups.visible + groups.hidden + [MenuGroups.dividerID])
        guard Set(ids[...anchor]).isSubset(of: known) else { throw ArrangementFailure.changed }
    }
}

enum CollectionTransition {
    static func systemExemptions(_ actual: [MenuItem]) -> Set<String> {
        Set(actual.filter { !$0.canHide && SystemComponentPolicy.identity(for: $0) != nil }.map(\.id))
    }

    static func validate(groups: MenuGroups, actual: [MenuItem]) throws {
        try CollectionRegion(groups: groups, actual: actual).validate(groups: groups)
    }

    /// Preserve the longest already-correct native subsequence. Fixed controls
    /// carry enough weight that a plan never picks one up merely to save moves.
    /// Legacy planner only; runtime switching does not use this arrangement.
    static func steps(groups: MenuGroups, collapsed: Bool, actual: [MenuItem]) throws -> [ArrangementStep] {
        let region = try CollectionRegion(groups: groups, actual: actual)
        try region.validate(groups: groups)
        let native = groups.followingNativeOrder(actual)
        let expected = native.order(collapsed: collapsed, available: Set(region.ids))
            .filter { region.participants.contains($0) }
        let local = Array(region.items[...region.anchor])
        guard Set(expected) == Set(local.map(\.id)) else { throw ArrangementFailure.changed }
        let ranks = Dictionary(uniqueKeysWithValues: expected.enumerated().map { ($0.element, $0.offset) })
        var scores = Array(repeating: 0, count: local.count)
        var previous = Array<Int?>(repeating: nil, count: local.count)
        for index in local.indices {
            let weight = local[index].canMove ? 1 : local.count + 1
            scores[index] = weight
            for earlier in 0..<index where ranks[local[earlier].id]! < ranks[local[index].id]! {
                if scores[earlier] + weight > scores[index] {
                    scores[index] = scores[earlier] + weight; previous[index] = earlier
                }
            }
        }
        var kept = Set<String>()
        var cursor = scores.indices.max(by: { scores[$0] < scores[$1] })
        while let index = cursor { kept.insert(local[index].id); cursor = previous[index] }
        guard local.filter({ !$0.canMove }).allSatisfy({ kept.contains($0.id) }) else { throw ArrangementFailure.fixed }
        var order = region.ids
        var result: [ArrangementStep] = []
        while kept.count < expected.count {
            var selected: (ArrangementStep, [String])?
            for (index, id) in expected.enumerated().reversed() where !kept.contains(id) {
                guard id != MenuGroups.toggleID else { throw ArrangementFailure.changed }
                var placements: [Placement] = []
                if let next = expected.dropFirst(index + 1).first(where: { kept.contains($0) }) { placements.append(.before(next)) }
                if let previous = expected.prefix(index).last(where: { kept.contains($0) }) { placements.append(.after(previous)) }
                for placement in placements {
                    guard let updated = ArrangementTransaction.inserting(id, at: placement, into: order) else { continue }
                    let preservesGroups = [Set(native.visible), Set(native.hidden)].allSatisfy { members in
                        updated.filter { members.contains($0) } == order.filter { members.contains($0) }
                    }
                    guard preservesGroups else { continue }
                    selected = (ArrangementStep(sourceID: id, placement: placement), updated)
                    break
                }
                if selected != nil { break }
            }
            // A step may go before or after an already-correct anchor. Choose
            // the side that also preserves group order if the user interrupts.
            guard let (step, updated) = selected else { throw ArrangementFailure.changed }
            result.append(step); order = updated; kept.insert(step.sourceID)
        }
        guard order.filter({ region.participants.contains($0) }) == expected else { throw ArrangementFailure.incomplete }
        return result
    }

    /// Width-only switching must never conceal a visible or unclassified item.
    /// Invalid old layouts require an explicit edit/recovery, not a move loop on click.
    static func validateNative(groups: MenuGroups, actual: [MenuItem]) throws {
        let ids = LayoutRules.ordered(actual).map(\.id)
        guard Set(ids).count == ids.count,
              let divider = ids.firstIndex(of: MenuGroups.dividerID),
              let toggle = ids.firstIndex(of: MenuGroups.toggleID) else { throw ArrangementFailure.changed }
        guard divider < toggle else { throw ArrangementFailure.layout }
        if let always = ids.firstIndex(of: MenuGroups.alwaysDividerID) {
            guard always < divider else { throw ArrangementFailure.layout }
            let exempt = systemExemptions(actual)
            guard Set(ids[..<always]).subtracting(exempt) == Set(groups.alwaysHidden).intersection(ids),
                  Set(ids[(always + 1)..<divider]).subtracting(exempt) == Set(groups.hidden).intersection(ids),
                  actual.filter({ (groups.hidden + groups.alwaysHidden).contains($0.id) }).allSatisfy(\.canHide) else {
                throw ArrangementFailure.layout
            }
        } else {
            guard groups.alwaysHidden.isEmpty else { throw ArrangementFailure.changed }
            let liveHidden = Set(groups.hidden).intersection(ids)
            guard !liveHidden.isEmpty else { return }
            guard Set(ids[..<divider]).subtracting(systemExemptions(actual)) == liveHidden,
                  actual.filter({ liveHidden.contains($0.id) }).allSatisfy(\.canHide) else { throw ArrangementFailure.changed }
        }
    }

    @MainActor
    static func perform(groups: MenuGroups, collapsed: Bool, actual: [MenuItem],
                        boundaryID: String = MenuGroups.dividerID,
                        read: () async throws -> [MenuItem],
                        resizeBoundary: (Bool, [MenuItem]) throws -> CGFloat) async throws -> [MenuItem] {
        try Task.checkCancellation()
        // Revealing must work even after a failed or interrupted edit.
        if collapsed { try validateNative(groups: groups, actual: actual) }
        let members = boundaryID == MenuGroups.alwaysDividerID ? groups.alwaysHidden : groups.hidden
        let hidden = Set(members).intersection(actual.map(\.id))
        let shouldHide = collapsed && !hidden.isEmpty
        let width = try resizeBoundary(shouldHide, actual)
        guard width.isFinite, width > 0 else { throw ArrangementFailure.changed }
        let beforeIDs = LayoutRules.ordered(actual).map(\.id)
        var exempt = systemExemptions(actual)
        let required = hidden.union([boundaryID, MenuGroups.toggleID]).union(
            Set(groups.alwaysHidden + [MenuGroups.alwaysDividerID]).intersection(actual.map(\.id)))
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(900))
        var diagnostic = ""
        repeat {
            try Task.checkCancellation()
            let current = try await read()
            exempt.formUnion(systemExemptions(current))
            let ids = LayoutRules.ordered(current).map(\.id), present = Set(ids)
            guard present.count == ids.count, required.isSubset(of: present) else { throw ArrangementFailure.changed }
            // The divider is the boundary; the button is only a freely placed control.
            // Unknown right-side items do not turn a native toggle into a global repair.
            if shouldHide { try validateNative(groups: groups, actual: current) }
            let retained = Set(beforeIDs).intersection(present).subtracting(exempt)
            let sameOrder = ids.filter { retained.contains($0) } == beforeIDs.filter { retained.contains($0) }
            // macOS owns non-hideable status indicators. Do not move them as
            // if they were ordinary visible members. Verify the boundary has
            // not pushed a previously visible indicator offscreen.
            let exemptionsSafe = actual.filter { exempt.contains($0.id) }.allSatisfy { old in
                guard let item = current.first(where: { $0.id == old.id }) else { return true }
                return item.window?.isOnScreen == true ||
                    (abs(item.frame.minX - old.frame.minX) <= 0.5 && abs(item.frame.minY - old.frame.minY) <= 0.5)
            }
            let sized = current.first(where: { $0.id == boundaryID }).map({ abs($0.frame.width - width) <= 0.5 }) == true
            let geometry = CollectionBoundaryGeometry.matches(current, before: actual, width: width, ignoringIDs: exempt, boundaryID: boundaryID)
            let separate = NativeLayoutAcknowledgement.hasNonoverlappingFrames(current.filter { required.contains($0.id) })
            diagnostic = "order=\(sameOrder) protected=\(exemptionsSafe) width=\(sized) geometry=\(geometry) separate=\(separate) " +
                current.map { "\($0.id):\($0.frame.minX):\($0.frame.width):\($0.window?.isOnScreen == true)" }.joined(separator: ",")
            if sameOrder && exemptionsSafe && sized && geometry && separate {
                return current
            }
            // This is an upper-bounded read-back, not a mandatory settling delay.
            try await Task.sleep(nanoseconds: 10_000_000)
        } while ContinuousClock.now < deadline
        Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").notice("native acknowledgement timeout: \(diagnostic, privacy: .public)")
        throw ArrangementFailure.incomplete
    }
}

/// Refresh known identities from native windows without querying every app's AX
/// tree on each click. Any unknown/missing window falls back to full discovery.
enum CollectionSnapshot {
    /// Menu backgrounds and unbound, offscreen Control Center placeholders are
    /// not extras. Keep every known window (including anonymous collected icons)
    /// and every newly visible/named window so real changes still force discovery.
    static func candidates(windows: [ItemWindow], items: [MenuItem]) -> [ItemWindow] {
        let known = Set(items.compactMap { $0.window?.id })
        return windows.filter { window in
            if known.contains(window.id) { return true }
            guard window.layer >= Int(CGWindowLevelForKey(.statusWindow)) else { return false }
            return window.isOnScreen || !window.title.isEmpty || window.ownerBundleID != "com.apple.controlcenter"
        }
    }

    static func resolve(items: [MenuItem], windows: [ItemWindow], ignoringChangesRightOf edge: CGFloat? = nil,
                        allowingMissing optionalIDs: Set<String> = []) -> [MenuItem]? {
        let known = Set(items.compactMap { $0.window?.id })
        guard known.count == items.count,
              Set(windows.map(\.id)).count == windows.count else { return nil }
        guard windows.allSatisfy({ window in
            known.contains(window.id) || edge.map { window.frame.minX >= $0 } == true
        }) else { return nil }
        var result: [MenuItem] = []
        for item in items {
            guard let old = item.window else { return nil }
            guard let window = windows.first(where: { $0.id == old.id }) else {
                if optionalIDs.contains(item.id) { continue }
                if let edge, old.frame.minX >= edge { continue }
                return nil
            }
            guard window.ownerPID == old.ownerPID, window.ownerBundleID == old.ownerBundleID,
                  abs(window.frame.midY - old.frame.midY) < 4 else { return nil }
            var refreshed = item
            refreshed.window = window; refreshed.frame = window.frame
            result.append(refreshed)
        }
        return result
    }
}
