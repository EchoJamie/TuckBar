/// Observation updates records even while macOS animates or changes neighbours.
/// Only ambiguous identities and an active user operation defer record adoption.
enum CollectionRecovery {
    static func accepts(_ actual: [MenuItem], canAccept: Bool) -> Bool {
        let ids = actual.map(\.id)
        return canAccept && Set(ids).count == ids.count &&
            MenuGroups.controlIDs.isSubset(of: Set(ids)) && actual.allSatisfy {
                let f = $0.frame
                return [f.minX, f.minY, f.width, f.height].allSatisfy(\.isFinite) && f.width > 0 && f.height > 0
            }
    }
}
