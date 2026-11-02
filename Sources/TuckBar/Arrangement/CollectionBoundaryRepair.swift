import Foundation

/// Repair our separators without moving application icons. A nil plan means
/// membership itself is interleaved and needs the shared group recovery.
enum CollectionBoundaryRepair {
    static let boundaryIDs: Set<String> = [MenuGroups.alwaysDividerID, MenuGroups.dividerID]

    /// A drop into an empty group needs only that group's boundary. Other
    /// partition differences belong to the explicit recovery action.
    @MainActor
    static func activateEmptySection(groups: MenuGroups, proposed: MenuGroups, sourceID: String, actual: [MenuItem],
                                     read: () async throws -> [MenuItem],
                                     move: (MenuItem, MenuItem, Placement) async throws -> Void) async throws -> [MenuItem] {
        guard let boundaryID = groups.unusedBoundaryIDs.subtracting(proposed.unusedBoundaryIDs).first else { return actual }
        let neighbours = Set(groups.visible + (boundaryID == MenuGroups.alwaysDividerID ? groups.hidden : []))
        guard let boundary = actual.first(where: { $0.id == boundaryID }),
              let target = LayoutRules.ordered(actual).first(where: {
                  $0.id != sourceID && neighbours.contains($0.id) && ($0.canHide || $0.id == MenuGroups.toggleID)
              }) else { throw ArrangementFailure.changed }
        let placement = Placement.before(target.id)
        if !LayoutRules.verified(sourceID: boundaryID, placement: placement, items: actual) {
            try await move(boundary, target, placement)
        }
        return try await read()
    }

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
        let known = Set(groups.visible + groups.hidden + groups.alwaysHidden).union(MenuGroups.controlIDs)
        func participants(_ items: [MenuItem]) throws -> [MenuItem] {
            let ordered = LayoutRules.ordered(items)
            guard let divider = ordered.firstIndex(where: { $0.id == MenuGroups.dividerID }) else { throw ArrangementFailure.changed }
            let ignored = CollectionTransition.systemExemptions(items)
            guard ordered[..<divider].allSatisfy({ known.contains($0.id) || ignored.contains($0.id) }) else {
                // A new unclassified item must be observed before anything hides it.
                throw ArrangementFailure.observation
            }
            return items.filter { known.contains($0.id) || ignored.contains($0.id) }
        }
        guard try plan(groups: groups, actual: participants(actual)) != nil else { return nil }
        var current = actual
        var moved = Set<String>()
        while let step = try plan(groups: groups, actual: participants(current))?.first {
            try Task.checkCancellation()
            let beforeRead = current
            current = try await read()
            let ignored = CollectionTransition.systemExemptions(beforeRead).union(CollectionTransition.systemExemptions(current))
            guard ArrangementTransaction.preservesSurvivingOrder(before: beforeRead, after: current,
                excluding: boundaryIDs.union(ignored)),
                current.contains(where: { $0.id == step.placement.targetID }) else { throw ArrangementFailure.changed }
            // Replan for ordinary membership changes before picking up a boundary.
            guard let refreshed = try plan(groups: groups, actual: participants(current)) else { throw ArrangementFailure.changed }
            guard let next = refreshed.first else { break }
            guard moved.insert(next.sourceID).inserted else { throw ArrangementFailure.incomplete }
            guard let source = current.first(where: { $0.id == next.sourceID }),
                  let target = current.first(where: { $0.id == next.placement.targetID }) else { throw ArrangementFailure.changed }
            let beforeMove = current
            try await move(source, target, next.placement)
            try Task.checkCancellation()
            current = try await read()
            guard current.contains(where: { $0.id == source.id }), current.contains(where: { $0.id == target.id }) else {
                throw ArrangementFailure.changed
            }
            guard LayoutRules.verified(sourceID: source.id, placement: next.placement, items: current.filter { !ignored.contains($0.id) }),
                  ArrangementTransaction.preservesSurvivingOrder(before: beforeMove, after: current, excluding: boundaryIDs.union(ignored)) else {
                throw ArrangementFailure.incomplete
            }
        }
        _ = try participants(current)
        try CollectionTransition.validateNative(groups: groups, actual: current)
        return current
    }
}
