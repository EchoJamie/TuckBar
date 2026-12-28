import Foundation

enum SettingsPage: String, CaseIterable {
    case arrangement, spacing, general
    var title: String {
        switch self { case .arrangement: return L10n.t("图标整理"); case .spacing: return L10n.t("图标间距"); case .general: return L10n.t("通用") }
    }
    var symbol: String {
        switch self { case .arrangement: return "menubar.rectangle"; case .spacing: return "arrow.left.and.right"; case .general: return "gearshape" }
    }
    var needsPreview: Bool { self != .general }
}
