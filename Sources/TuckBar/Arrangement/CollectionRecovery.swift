/// A stable mismatch gets one automatic attempt. Failure/cancellation requires
/// manual retry until a valid partition is observed again.
struct CollectionRecovery {
    private var previous: [MenuItem] = []
    private var attempted = false

    mutating func observe(needsRepair: Bool, actual: [MenuItem], canStart: Bool) -> Bool {
        guard needsRepair else {
            self = Self()
            return false
        }
        guard !attempted else { return false }
        guard canStart else {
            previous = []
            return false
        }
        let stable = !previous.isEmpty && PreviewGeometry.sameLayout(previous, actual)
        previous = actual
        guard stable else { return false }
        markAttempted()
        return true
    }

    mutating func markAttempted() {
        previous = []
        attempted = true
    }
}
