import Foundation
import os

struct ArrangementStep {
    let sourceID: String
    let placement: Placement
}

enum ArrangementFailure: LocalizedError {
    case changed, layout, fixed, incomplete, observation
    var errorDescription: String? {
        switch self {
        case .changed: return L10n.t("整理期间图标已变化，本次调整已停止，请刷新后重试。")
        case .layout: return L10n.t("图标分组与菜单栏实际位置不一致。")
        case .fixed: return L10n.t("目标排列需要移动 macOS 固定组件，本次调整已停止。")
        case .incomplete: return L10n.t("系统未完成收纳区域调整，已停止并保留实际位置。")
        case .observation: return L10n.t("菜单栏图标尚未完整读取，本次操作已停止，请刷新后重试。")
        }
    }
}

enum ArrangementTransaction {
    /// Pure preparation shared by the editor and its offline drag regressions.
    static func singleEdit(groups: MenuGroups, actual: [MenuItem], sourceID: String, placement: Placement) throws
        -> (expected: [String], ignored: Set<String>, first: ArrangementStep) {
        // Only system indicators physically inside an active collection are
        // exempt from its order. Visible indicators remain real neighbours.
        // An unused divider cannot define this region: it may sit among visible items.
        let ids = LayoutRules.ordered(actual).map(\.id)
        let boundary = !groups.hidden.isEmpty ? MenuGroups.dividerID :
            (!groups.alwaysHidden.isEmpty ? MenuGroups.alwaysDividerID : nil)
        let concealedSide: Set<String>
        if let boundary {
            guard let index = ids.firstIndex(of: boundary) else { throw ArrangementFailure.changed }
            concealedSide = Set(ids[..<index])
        } else { concealedSide = [] }
        let ignored = CollectionTransition.systemExemptions(actual).intersection(concealedSide).union(groups.unusedBoundaryIDs)
            .subtracting([sourceID, placement.targetID])
        let groupOrder = groups.nativeOrder(available: Set(actual.map(\.id))).filter { !ignored.contains($0) }
        guard let index = groupOrder.firstIndex(of: sourceID) else { throw ArrangementFailure.changed }
        let first: ArrangementStep
        if !MenuGroups.controlIDs.contains(placement.targetID) { first = ArrangementStep(sourceID: sourceID, placement: placement) }
        else if index + 1 < groupOrder.count { first = ArrangementStep(sourceID: sourceID, placement: .before(groupOrder[index + 1])) }
        else if index > 0 { first = ArrangementStep(sourceID: sourceID, placement: .after(groupOrder[index - 1])) }
        else { throw ArrangementFailure.changed }
        guard let expected = inserting(sourceID, at: first.placement, into: ids.filter { !ignored.contains($0) }) else {
            throw ArrangementFailure.changed
        }
        return (expected, ignored, first)
    }

    /// Appearance/disappearance does not reorder surviving neighbours.
    static func preservesSurvivingOrder(before: [MenuItem], after: [MenuItem], excluding: Set<String>) -> Bool {
        let old = LayoutRules.ordered(before).map(\.id), new = LayoutRules.ordered(after).map(\.id)
        guard Set(old).count == old.count, Set(new).count == new.count else { return false }
        let retained = Set(old).intersection(new).subtracting(excluding)
        return old.filter { retained.contains($0) } == new.filter { retained.contains($0) }
    }

    /// An editor drop owns one source. If the rest of the layout needs repair,
    /// leave that to the explicit recovery action instead of moving neighbours.
    @MainActor
    static func applySingle(expected: [String], first: ArrangementStep, actual: [MenuItem],
                            read: () async throws -> [MenuItem],
                            move: (MenuItem, MenuItem, Placement) async throws -> Void) async throws -> [MenuItem] {
        try Task.checkCancellation()
        guard actual.filter({ $0.id == first.sourceID }).count == 1,
              actual.filter({ $0.id == first.placement.targetID }).count == 1,
              let source = actual.first(where: { $0.id == first.sourceID }), source.canMove,
              let target = actual.first(where: { $0.id == first.placement.targetID }) else { throw ArrangementFailure.changed }
        let participants = Set(expected)
        if !LayoutRules.verified(sourceID: source.id, placement: first.placement, items: actual.filter { participants.contains($0.id) }) {
            try await move(source, target, first.placement)
        }
        try Task.checkCancellation()
        let after = try await read()
        guard after.filter({ $0.id == source.id }).count == 1, after.filter({ $0.id == target.id }).count == 1,
              let moved = after.first(where: { $0.id == source.id }),
              let destination = after.first(where: { $0.id == target.id }),
              moved.window?.id == source.window?.id, moved.window?.ownerPID == source.window?.ownerPID,
              destination.window?.id == target.window?.id, destination.window?.ownerPID == target.window?.ownerPID else {
            throw ArrangementFailure.changed
        }
        guard LayoutRules.verified(sourceID: source.id, placement: first.placement, items: after.filter { participants.contains($0.id) }),
              NativeLayoutAcknowledgement.hasNonoverlappingFrames([moved, destination]) else { throw ArrangementFailure.incomplete }
        return after
    }

    /// Editing owns the old/new collection region and every neighbour crossed
    /// by the source. Unrelated right-hand items stay outside the transaction.
    static func localScope(expected: [String], actual: [MenuItem], first: ArrangementStep?) throws -> Set<String> {
        let ids = LayoutRules.ordered(actual).map(\.id)
        guard Set(ids).count == ids.count, Set(expected).count == expected.count,
              let oldAnchor = ids.firstIndex(of: MenuGroups.toggleID),
              let newAnchor = expected.firstIndex(of: MenuGroups.toggleID) else { throw ArrangementFailure.changed }
        var scope = Set(ids[...oldAnchor]).union(expected[...newAnchor])
        if let first {
            for order in [ids, expected] {
                guard let source = order.firstIndex(of: first.sourceID),
                      let target = order.firstIndex(of: first.placement.targetID) else { throw ArrangementFailure.changed }
                scope.formUnion(order[min(source, target)...max(source, target)])
            }
        }
        guard scope.isSubset(of: Set(expected)), scope.isSubset(of: Set(ids)) else { throw ArrangementFailure.changed }
        return scope
    }

    @MainActor
    static func applyLocal(expected: [String], first: ArrangementStep? = nil,
                           read: () async throws -> [MenuItem],
                           move: (MenuItem, MenuItem, Placement) async throws -> Void) async throws -> [MenuItem] {
        let initial = try await read()
        let present = Set(initial.map(\.id))
        guard Set(expected).intersection(MenuGroups.controlIDs).isSubset(of: present) else { throw ArrangementFailure.changed }
        if let first {
            guard present.contains(first.sourceID), present.contains(first.placement.targetID) else { throw ArrangementFailure.changed }
        }
        let expected = expected.filter { present.contains($0) }
        let ordered = LayoutRules.ordered(initial).map(\.id)
        guard let anchor = ordered.firstIndex(of: MenuGroups.toggleID) else { throw ArrangementFailure.changed }
        guard Set(ordered[...anchor]).isSubset(of: Set(expected)) else { throw ArrangementFailure.observation }
        let scope = try localScope(expected: expected, actual: initial, first: first)
        var latest = initial
        _ = try await apply(expected: expected.filter { scope.contains($0) }, first: first, allowingRemovedItems: true, read: {
            latest = try await read()
            let ids = LayoutRules.ordered(latest).map(\.id)
            guard Set(ids).count == ids.count, let anchor = ids.firstIndex(of: MenuGroups.toggleID) else { throw ArrangementFailure.changed }
            guard Set(ids[...anchor]).isSubset(of: scope) else { throw ArrangementFailure.observation }
            return latest.filter { scope.contains($0.id) }
        }, move: move)
        return latest
    }

    static func inserting(_ sourceID: String, at placement: Placement, into order: [String]) -> [String]? {
        guard sourceID != placement.targetID, order.contains(sourceID) else { return nil }
        var result = order.filter { $0 != sourceID }
        guard let target = result.firstIndex(of: placement.targetID) else { return nil }
        switch placement {
        case .before: result.insert(sourceID, at: target)
        case .after: result.insert(sourceID, at: target + 1)
        }
        return result
    }

    static func nextStep(expected: [String], actual: [MenuItem]) throws -> ArrangementStep? {
        let expectedIDs = Set(expected)
        let ordered = LayoutRules.ordered(actual)
        let ids = ordered.map(\.id)
        guard ids.count == expected.count, Set(ids) == expectedIDs else { throw ArrangementFailure.changed }
        guard ids != expected else { return nil }
        // Repair from the right, so existing group members are not displaced by an
        // insertion. Every step is based on a fresh native read-back.
        for index in expected.indices.dropLast().reversed() {
            let left = expected[index], right = expected[index + 1]
            guard !LayoutRules.verified(sourceID: left, placement: .before(right), items: ordered) else { continue }
            if ordered.first(where: { $0.id == left })?.canMove == true {
                return ArrangementStep(sourceID: left, placement: .before(right))
            }
            if ordered.first(where: { $0.id == right })?.canMove == true {
                return ArrangementStep(sourceID: right, placement: .after(left))
            }
            if let leftIndex = ids.firstIndex(of: left), let rightIndex = ids.firstIndex(of: right), leftIndex < rightIndex {
                for obstacle in ordered[(leftIndex + 1)..<rightIndex] where obstacle.canMove {
                    guard let destination = expected.firstIndex(of: obstacle.id) else { continue }
                    return ArrangementStep(sourceID: obstacle.id,
                                           placement: destination < index ? .before(left) : .after(right))
                }
            }
            throw ArrangementFailure.fixed
        }
        throw ArrangementFailure.incomplete
    }

    @MainActor
    static func apply(expected: [String], first: ArrangementStep? = nil, allowingRemovedItems: Bool = false,
                      read: () async throws -> [MenuItem],
                      move: (MenuItem, MenuItem, Placement) async throws -> Void) async throws -> [MenuItem] {
        var actual = try await read()
        var expected = expected
        var preferred = first
        var unchanged = 0
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        for _ in 0 ..< min(48, max(2, expected.count * 2)) {
            try Task.checkCancellation()
            if allowingRemovedItems {
                let present = Set(actual.map(\.id))
                guard Set(expected).intersection(MenuGroups.controlIDs).isSubset(of: present) else { throw ArrangementFailure.changed }
                expected.removeAll { !present.contains($0) }
            }
            guard let repair = try nextStep(expected: expected, actual: actual) else { return actual }
            guard ContinuousClock.now < deadline else { throw ArrangementFailure.incomplete }
            let step = preferred ?? repair
            preferred = nil
            guard let source = actual.first(where: { $0.id == step.sourceID }),
                  let target = actual.first(where: { $0.id == step.placement.targetID }) else { throw ArrangementFailure.changed }
            try await move(source, target, step.placement)
            let after = try await read()
            guard after.contains(where: { $0.id == source.id }), after.contains(where: { $0.id == target.id }) else {
                throw ArrangementFailure.changed
            }
            unchanged = LayoutRules.ordered(actual).map(\.id) == LayoutRules.ordered(after).map(\.id) ? unchanged + 1 : 0
            actual = after
            if unchanged >= 2 { throw ArrangementFailure.incomplete }
        }
        guard try nextStep(expected: expected, actual: actual) == nil else { throw ArrangementFailure.incomplete }
        return actual
    }
}
