import AppKit
import os

/// Completion follows the native result. A timeout bounds a failed move; it is
/// not an unconditional sleep after every successful move.
enum NativeLayoutAcknowledgement {
    static func hasNonoverlappingFrames(_ items: [MenuItem]) -> Bool {
        let ordered = LayoutRules.ordered(items)
        return !ordered.isEmpty && Set(ordered.map(\.id)).count == ordered.count &&
            ordered.allSatisfy {
                let f = $0.frame
                return [f.minX, f.minY, f.width, f.height].allSatisfy(\.isFinite) && f.width > 0 && f.height > 0
            } && zip(ordered, ordered.dropFirst()).allSatisfy {
                $0.frame.maxX <= $1.frame.minX + 0.5 && abs($0.frame.midY - $1.frame.midY) < 4
            }
    }

    @MainActor
    static func wait(source: MenuItem, target: MenuItem, placement: Placement,
                     timeout: Duration = .milliseconds(900),
                     read: () async throws -> [MenuItem]) async throws -> [MenuItem] {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let started = ProcessInfo.processInfo.systemUptime
        var latest: [MenuItem] = []
        var reads = 0
        func record(_ result: String) {
            let positions = latest.filter { $0.id == source.id || $0.id == target.id }.map(\.arrangementDescription).joined(separator: "; ")
            Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").notice(
                "native verification result=\(result, privacy: .public) source=\(source.id, privacy: .public) placement=\(String(describing: placement), privacy: .public) reads=\(reads, privacy: .public) ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public) order=\(LayoutRules.ordered(latest).map(\.id).joined(separator: ","), privacy: .public) positions=\(positions, privacy: .public)")
        }
        repeat {
            try Task.checkCancellation()
            let current = try await read()
            latest = current; reads += 1
            guard Set(current.map(\.id)).count == current.count,
                  let moved = current.first(where: { $0.id == source.id }),
                  let destination = current.first(where: { $0.id == target.id }),
                  moved.window?.id == source.window?.id,
                  moved.window?.ownerPID == source.window?.ownerPID,
                  destination.window?.id == target.window?.id,
                  destination.window?.ownerPID == target.window?.ownerPID else {
                record("identity-changed")
                throw ArrangementFailure.changed
            }
            if LayoutRules.verified(sourceID: source.id, placement: placement, items: current),
               hasNonoverlappingFrames([moved, destination]) {
                record("accepted")
                return current
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        } while ContinuousClock.now < deadline
        record("timeout")
        throw ArrangementFailure.incomplete
    }
}
