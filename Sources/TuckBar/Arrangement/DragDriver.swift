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

/// A bounded Command-drag using public Quartz events. No system preference writes.
/// The caller must read the actual layout back; event posting alone proves nothing.
@MainActor
enum DragDriver {
    static func move(from start: CGPoint, to end: CGPoint) async throws {
        guard AXIsProcessTrusted() else { throw DragError.permission }
        let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
        guard !CGEventSource.buttonState(.combinedSessionState, button: .left),
              !CGEventSource.buttonState(.combinedSessionState, button: .right),
              CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty else { throw DragError.mouseBusy }
        guard let source = CGEventSource(stateID: .hidSystemState), let cursor = CGEvent(source: nil)?.location else {
            throw DragError.eventCreation
        }
        // Prepare the entire gesture before pressing the mouse, so allocation failure
        // cannot leave a button held down.
        func event(_ type: CGEventType, _ point: CGPoint) throws -> CGEvent {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: point, mouseButton: .left) else { throw DragError.eventCreation }
            event.flags = .maskCommand
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            return event
        }
        let down = try event(.leftMouseDown, start)
        let up = try event(.leftMouseUp, end)
        let steps = try (1...18).map { index -> CGEvent in
            let ratio = CGFloat(index) / 18
            return try event(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * ratio, y: start.y))
        }
        var expected = start
        var interrupted = false
        down.post(tap: .cghidEventTap)
        defer {
            up.location = expected
            up.post(tap: .cghidEventTap)
            // Do not steal the cursor back if the user took over.
            if !interrupted { CGWarpMouseCursorPosition(cursor) }
        }
        for step in steps {
            try await Task.sleep(nanoseconds: 20_000_000)
            if let actual = CGEvent(source: nil)?.location,
               hypot(actual.x - expected.x, actual.y - expected.y) > 35 {
                interrupted = true
                expected = actual
                throw DragError.interrupted
            }
            try Task.checkCancellation()
            step.post(tap: .cghidEventTap)
            expected = step.location
        }
    }
}
