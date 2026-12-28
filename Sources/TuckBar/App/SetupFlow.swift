/// The same gate controls both the screen and menu-bar activation.
/// Preference to run is retained while permission or a conflicting app blocks setup.
struct SetupFlow {
    enum Stage: Int, CaseIterable {
        case permission, conflict, arrangement

        var title: String {
            switch self {
            case .permission: return L10n.t("授予权限")
            case .conflict: return L10n.t("检查冲突")
            case .arrangement: return L10n.t("整理图标")
            }
        }
    }

    let trusted: Bool
    let screenCaptureTrusted: Bool
    let hasConflicts: Bool
    let wantsManagement: Bool

    var stage: Stage {
        if !trusted || !screenCaptureTrusted { return .permission }
        if hasConflicts { return .conflict }
        return .arrangement
    }

    var shouldManage: Bool { stage == .arrangement && wantsManagement }
}
