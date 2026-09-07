import Foundation

/// Repair our separators without moving application icons. A nil plan means
/// membership itself is interleaved and needs an explicit group recovery.
enum CollectionBoundaryRepair {
    static let boundaryIDs: Set<String> = [MenuGroups.alwaysDividerID, MenuGroups.dividerID]

    static func plan(groups: MenuGroups, actual: [MenuItem]) throws -> [ArrangementStep]? {
        let ignored = CollectionTransition.systemExemptions(actual)
        let ids = LayoutRules.ordered(actual).map(\.id).filter { !ignored.contains($0) }
        guard Set(ids).count == ids.count, MenuGroups.controlIDs.isSubset(of: Set(ids)) else {
            throw ArrangementFailure.changed
        }
        let native = groups.followingNativeOrder(actual)
        let expected = native.nativeOrder(available: Set(ids))
        guard Set(expected) == Set(ids),
              ids.filter({ !boundaryIDs.contains($0) }) == expected.filter({ !boundaryIDs.contains($0) }) else {
            return nil
        }
        var order = ids
        var steps: [ArrangementStep] = []
        // The regular divider is placed first so it is a reliable target when
        // the ordinary group is empty. The toggle is never a repair source.
        for boundary in [MenuGroups.dividerID, MenuGroups.alwaysDividerID] {
            guard let index = expected.firstIndex(of: boundary), index + 1 < expected.count else {
                throw ArrangementFailure.changed
            }
            let placement = Placement.before(expected[index + 1])
            guard let updated = ArrangementTransaction.inserting(boundary, at: placement, into: order) else {
                throw ArrangementFailure.changed
            }
            if updated != order {
                steps.append(ArrangementStep(sourceID: boundary, placement: placement))
                order = updated
            }
        }
        guard order == expected else { throw ArrangementFailure.layout }
        return steps
    }

    @MainActor
    static func perform(groups: MenuGroups, actual: [MenuItem],
                        read: () async throws -> [MenuItem],
                        move: (MenuItem, MenuItem, Placement) async throws -> Void) async throws -> [MenuItem]? {
        guard let steps = try plan(groups: groups, actual: actual) else { return nil }
        let ignored = CollectionTransition.systemExemptions(actual)
        let originalItems = LayoutRules.ordered(actual).map(\.id).filter { !boundaryIDs.contains($0) && !ignored.contains($0) }
        var current = actual
        for step in steps {
            try Task.checkCancellation()
            // Re-read before each pickup; app restart/removal mid-repair is a
            // real conflict, unlike the stale separator position being repaired.
            current = try await read()
            guard LayoutRules.ordered(current).map(\.id).filter({ !boundaryIDs.contains($0) && !ignored.contains($0) }) == originalItems,
                  let source = current.first(where: { $0.id == step.sourceID }),
                  let target = current.first(where: { $0.id == step.placement.targetID }) else {
                throw ArrangementFailure.changed
            }
            try await move(source, target, step.placement)
            try Task.checkCancellation()
            current = try await read()
            guard LayoutRules.verified(sourceID: source.id, placement: step.placement, items: current.filter { !ignored.contains($0.id) }),
                  LayoutRules.ordered(current).map(\.id).filter({ !boundaryIDs.contains($0) && !ignored.contains($0) }) == originalItems else {
                throw ArrangementFailure.incomplete
            }
        }
        try CollectionTransition.validateNative(groups: groups, actual: current)
        return current
    }
}
