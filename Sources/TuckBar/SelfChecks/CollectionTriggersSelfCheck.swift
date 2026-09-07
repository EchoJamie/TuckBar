import Foundation

enum CollectionTriggersSelfCheck {
    static func run() -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        let defaults = CollectionTriggerPreferences()
        check(defaults.click && !defaults.scroll, "新安装或升级缺少设置时，点击开启、滑动关闭")
        var preferences = defaults
        preferences.scroll = true
        check(preferences.click && preferences.scroll, "开启滑动不关闭点击")
        preferences.click = false
        check(!preferences.click && preferences.scroll, "关闭点击不关闭滑动")
        preferences.scroll = false
        check(!preferences.click && !preferences.scroll, "两种触发方式均可独立关闭")
        let restored = CollectionTriggerPreferences(values: preferences.storedValues)
        check(restored == preferences, "显式关闭的点击设置保存后不会被默认开启覆盖")
        check(CollectionTriggerPreferences(values: [CollectionTriggerPreferences.scrollKey: true]).click,
              "只保存滑动设置时仍沿用默认点击开启")
        var gesture = MenuBarScrollGesture()
        check(gesture.target(deltaX: 0, deltaY: 4, precise: true, timestamp: 1, began: true) == nil,
              "触控板轻微抖动不触发切换")
        check(gesture.target(deltaX: 0, deltaY: 7, precise: true, timestamp: 1.02) == true,
              "用户纠正：正向垂直滑动累计达阈值后指定收起")
        check(gesture.target(deltaX: 0, deltaY: -40, precise: true, timestamp: 1.04) == nil,
              "同一次手势不因回弹反复切换")
        check(gesture.target(deltaX: 0, deltaY: -40, precise: true, timestamp: 1.5, momentum: true) == nil,
              "惯性尾部即使超过间隔也不触发反向切换")
        check(gesture.target(deltaX: 0, deltaY: -12, precise: true, timestamp: 2, began: true) == false,
              "用户纠正：下一次反向滑动独立指定展开")
        check(gesture.target(deltaX: 0, deltaY: 20, precise: true, timestamp: 2.1, ended: true) == nil,
              "结束或取消事件只重置手势")
        check(gesture.target(deltaX: 20, deltaY: 2, precise: true, timestamp: 3, began: true) == nil,
              "横向为主的滚动不切换收纳")
        check(gesture.target(deltaX: 0, deltaY: 12, precise: true, timestamp: 3.1, eligible: false) == nil,
              "菜单栏之外及未获准的滚动不触发且清除累计")
        check(gesture.target(deltaX: 0, deltaY: 3, precise: true, timestamp: 3.2) == nil,
              "移出菜单栏后的旧增量不能用于下一次触发")
        check(gesture.target(deltaX: 0, deltaY: -12, precise: true, timestamp: 4) == false,
              "无阶段信息时空闲间隔划分下一次滑动")
        gesture.reset()
        check(gesture.target(deltaX: 0, deltaY: 1, precise: false, timestamp: 5) == true,
              "普通鼠标滚轮无需触控板的大像素阈值")
        check(gesture.target(deltaX: 0, deltaY: -1, precise: false, timestamp: 5.1) == false,
              "无阶段滚轮反转立即指定相反状态")
        check(gesture.target(deltaX: 0, deltaY: .nan, precise: true, timestamp: 6) == nil,
              "异常事件数据不会触发切换")
        return passed
    }
}
