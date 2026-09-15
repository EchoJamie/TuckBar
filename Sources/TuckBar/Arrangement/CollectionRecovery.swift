/// Stable observations update records; automatic work is limited to boundary widths.
struct CollectionRecovery {
    private var previous: [MenuItem] = []
    private var attempted = false

    mutating func accept(_ actual: [MenuItem], complete: Bool, canAccept: Bool) -> Bool {
        let ids = actual.map(\.id)
        guard complete, canAccept, Set(ids).count == ids.count,
              MenuGroups.controlIDs.isSubset(of: Set(ids)),
              NativeLayoutAcknowledgement.hasNonoverlappingFrames(actual) else {
            invalidateObservation()
            return false
        }
        let stable = !previous.isEmpty && PreviewGeometry.sameLayout(previous, actual)
        previous = actual
        return stable
    }

    mutating func shouldUpdatePresentation(needed: Bool) -> Bool {
        guard needed else { attempted = false; return false }
        guard !attempted else { return false }
        markAttempted()
        return true
    }

    mutating func invalidateObservation() { previous = [] }

    mutating func markAttempted() {
        invalidateObservation()
        attempted = true
    }
}
