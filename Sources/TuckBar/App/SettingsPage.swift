import Foundation

enum SettingsPage: String, CaseIterable {
    case arrangement, spacing, general
    var title: String {
        switch self { case .arrangement: return "图标整理"; case .spacing: return "图标间距"; case .general: return "通用" }
    }
    var symbol: String {
        switch self { case .arrangement: return "menubar.rectangle"; case .spacing: return "arrow.left.and.right"; case .general: return "gearshape" }
    }
    var needsPreview: Bool { self != .general }
}
