import AppKit
import ApplicationServices

enum DragError: LocalizedError {
    case permission, mouseBusy, eventCreation, interrupted
    var errorDescription: String? {
        switch self {
        case .permission: return "请先在系统设置中允许 TuckBar 使用辅助功能。"
        case .mouseBusy: return "请松开鼠标和修饰键后重试。"
        case .eventCreation: return "无法创建菜单栏拖动事件。"
        case .interrupted: return "检测到鼠标移动，已停止调整。请重试。"
        }
    }
}
