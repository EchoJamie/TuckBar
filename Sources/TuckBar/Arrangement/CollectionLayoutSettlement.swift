import AppKit

/// Native order can become correct before the system's layout animation ends.
/// Keep one stable reference so slow movement cannot pass as per-frame rounding.
struct CollectionLayoutSettlement {
    private var reference: [MenuItem] = []
    private var since: TimeInterval?

    mutating func observe(_ items: [MenuItem], at time: TimeInterval) -> Bool {
        let ordered = LayoutRules.ordered(items)
        let valid = !ordered.isEmpty && Set(ordered.map(\.id)).count == ordered.count &&
            ordered.allSatisfy { item in
                let f = item.frame
                return [f.minX, f.minY, f.width, f.height].allSatisfy(\.isFinite) && f.width > 0 && f.height > 0
            } && zip(ordered, ordered.dropFirst()).allSatisfy { left, right in
                left.frame.maxX <= right.frame.minX + 0.5 && abs(left.frame.midY - right.frame.midY) < 4
            }
        guard valid else { reference = []; since = nil; return false }
        let same = reference.count == ordered.count && zip(reference, ordered).allSatisfy { left, right in
            left.id == right.id && abs(left.frame.minX - right.frame.minX) <= 0.5 &&
                abs(left.frame.minY - right.frame.minY) <= 0.5 &&
                abs(left.frame.width - right.frame.width) <= 0.5 && abs(left.frame.height - right.frame.height) <= 0.5
        }
        guard same, let since else { reference = ordered; since = time; return false }
        return time - since >= 0.05
    }
}

enum CollectionBoundaryGeometry {
    /// A width change translates everything up to the divider, while its right
    /// neighbours stay anchored. Permit a common translation from right-side
    /// system changes, but reject a mixture of old and new window coordinates.
    static func matches(_ current: [MenuItem], before: [MenuItem], width: CGFloat, ignoringIDs: Set<String> = [], boundaryID: String = MenuGroups.dividerID) -> Bool {
        let initial = LayoutRules.ordered(before)
        guard let dividerIndex = initial.firstIndex(where: { $0.id == boundaryID }),
              let oldAnchor = initial.first(where: { $0.id == MenuGroups.toggleID }),
              let anchor = current.first(where: { $0.id == MenuGroups.toggleID }) else { return false }
        let translation = anchor.frame.minX - oldAnchor.frame.minX
        let delta = initial[dividerIndex].frame.width - width
        let present = Set(current.map(\.id))
        let latest = LayoutRules.ordered(current)
        let anchorIndex = initial.firstIndex { $0.id == MenuGroups.toggleID }!
        let currentAnchorIndex = latest.firstIndex { $0.id == MenuGroups.toggleID }!
        let originalIDs = Set(initial.map(\.id))
        // Normal appearance/disappearance changes occupied slots, independently
        // of boundary resizing. Retained members must still match their geometry.
        let removed = initial.indices.filter { !present.contains(initial[$0].id) && $0 < anchorIndex && !ignoringIDs.contains(initial[$0].id) }
        let added = latest.indices.filter { !originalIDs.contains(latest[$0].id) && $0 < currentAnchorIndex && !ignoringIDs.contains(latest[$0].id) }
        func spaceOnRight(of item: MenuItem, in items: [MenuItem]) -> CGFloat {
            items.filter { ignoringIDs.contains($0.id) && $0.frame.minX >= item.frame.maxX - 0.5 }
                .reduce(0) { $0 + $1.frame.width }
        }
        // macOS can move a non-hideable indicator across the divider during
        // its resize. Account for the space it now occupies to each item's
        // right, relative to the button used as our translation reference.
        let anchorSpaceChange = spaceOnRight(of: oldAnchor, in: initial) - spaceOnRight(of: anchor, in: current)
        return initial.enumerated().allSatisfy { index, old in
            if ignoringIDs.contains(old.id) { return true }
            guard let item = current.first(where: { $0.id == old.id }) else { return true }
            let released = removed.filter { $0 > index }.reduce(CGFloat.zero) {
                $0 + initial[$1 + 1].frame.minX - initial[$1].frame.minX
            }
            let occupied = added.filter { latest[$0].frame.minX >= item.frame.maxX - 0.5 }.reduce(CGFloat.zero) {
                $0 + latest[$1 + 1].frame.minX - latest[$1].frame.minX
            }
            let systemSpaceChange = spaceOnRight(of: old, in: initial) - spaceOnRight(of: item, in: current) - anchorSpaceChange
            var expected = old.frame.offsetBy(dx: translation + released - occupied + systemSpaceChange + (index <= dividerIndex ? delta : 0), dy: 0)
            if index == dividerIndex { expected.size.width = width }
            return abs(item.frame.minX - expected.minX) <= 0.5 && abs(item.frame.minY - expected.minY) <= 0.5 &&
                abs(item.frame.width - expected.width) <= 0.5 && abs(item.frame.height - expected.height) <= 0.5
        }
    }
}
