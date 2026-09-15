import AppKit
import ApplicationServices

enum EditorSelfCheck {
    @MainActor static func run() -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        let groups = MenuGroups(visible: ["music", MenuGroups.toggleID, "sound"], hidden: ["a", "b"])
        let moved = groups.moving(MenuGroups.toggleID, to: .after("sound"), section: .visible)
        check(moved?.visible == ["music", "sound", MenuGroups.toggleID], "TuckBar 可在常驻图标之间自由排序")
        check(groups.order(collapsed: false, available: Set(groups.visible + groups.hidden)) == ["music", MenuGroups.dividerID, "a", "b", MenuGroups.toggleID, "sound"], "旧规划器保持常驻项相对顺序")
        check(groups.moving(MenuGroups.toggleID, to: .before("a"), section: .disabled) == nil, "TuckBar 不能进入完全隐藏")
        var drag = EditorDrag(sourceID: "music", width: 180, destination: .visible, index: 0)
        check(EditorDrag.insertion(at: 25, widths: [24, 180, 24]) == 1, "宽图标按真实宽度占位，不按统一小格切分")
        check(EditorDrag.insertion(at: 205, widths: [24, 180, 24]) == 2, "宽图标右侧插入正确")
        check(EditorDrag.insertion(at: 625, widths: [24, 180, 24], origin: 600) == 1,
              "右对齐后的拖放命中使用实际图标起点")
        check(EditorDrag.insertion(at: 500, widths: [24, 180, 24], origin: 600) == 0 &&
              EditorDrag.insertion(at: 900, widths: [24, 180, 24], origin: 600) == 3,
              "右对齐留白可插入最左侧，右端可追加且不颠倒图标顺序")
        drag.destination = .hidden; drag.index = 1
        check(drag.width == 180 && drag.destination == .hidden, "跨区域只迁移一个等宽占位")
        drag.destination = nil
        check(drag.destination == nil && groups.hidden == ["a", "b"], "离开区域移除占位但不改成员")
        let placeholder = (index: 1, frame: CGRect(x: 124, y: 0, width: 24, height: 24))
        drag.updateDestination(.hidden, at: 136, widths: [24, 24], origin: 100, placeholder: placeholder)
        check(drag.destination == .hidden && drag.index == 1,
              "离开后在旧占位未重绘前重新进入，接受落点必须同步恢复目标分区")
        drag.destination = .visible; drag.index = 0
        drag.updateDestination(.hidden, at: 124, widths: [24, 24], origin: 100, placeholder: placeholder)
        check(drag.destination == .hidden && drag.index == 1,
              "跨行重入旧占位使用当前行显示的槽位，不沿用另一行的索引")
        drag.updateDestination(.hidden, at: 148, widths: [24, 24], origin: 100, placeholder: placeholder)
        check(drag.index == 1, "占位左右边缘均保持同一插入槽位")
        drag.updateDestination(.hidden, at: 160, widths: [24, 24], origin: 100, placeholder: placeholder)
        check(drag.index == 2, "越过占位后扣除其宽度，落在右侧邻居之后")
        drag.updateDestination(.visible, at: 100, widths: [24, 24], origin: 100, placeholder: nil)
        check(drag.destination == .visible && drag.index == 0, "无占位的目标行仍按右对齐位置正常插入")
        let anchor = EditorDrag(sourceID: MenuGroups.toggleID, width: 26, destination: .visible, index: 1)
        check(anchor.accepts(.visible, canHide: false) && !anchor.accepts(.hidden, canHide: true) && !anchor.accepts(.disabled, canHide: true), "TuckBar 接受显示区拖动，拒绝两种隐藏区")

        return passed
    }
}
