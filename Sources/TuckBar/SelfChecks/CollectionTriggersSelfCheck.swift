import AppKit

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
        let screenB = CGRect(x: 0, y: 0, width: 1500, height: 1000)
        let screenA = CGRect(x: -1800, y: -1200, width: 1800, height: 1200)
        func host(_ id: CGWindowID, display: CGRect, shown: Bool = true) -> ItemWindow {
            ItemWindow(id: id, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "local.tuckbar.preview",
                       frame: CGRect(x: display.maxX - 100, y: display.minY, width: 36, height: 30), layer: 25, isOnScreen: shown)
        }
        let pointA = CGPoint(x: -600, y: -1190), pointB = CGPoint(x: 800, y: 10)
        let liveA = host(1, display: screenA), liveB = host(2, display: screenB)
        check(MenuBarScrollRegion.display(at: pointA, displays: [screenB, screenA]) == screenA,
              "事件按实际屏幕定位，支持左上方负坐标显示器")
        check(MenuBarScrollRegion.contains(pointA, display: screenA, windows: [liveA, liveB], toggleLength: 26),
              "B 屏有菜单栏时仍接受 A 屏当前可见菜单栏滑动，不要求先点击")
        check(MenuBarScrollRegion.contains(pointB, display: screenB, windows: [liveA, liveB], toggleLength: 26),
              "A 到 B 往返滑动同样有效，不将另一屏可见副本作为拦截条件")
        check(MenuBarScrollRegion.contains(pointA, display: screenA, windows: [liveA, host(2, display: screenB, shown: false)], toggleLength: 26),
              "切屏后旧屏宿主不可见不影响新屏滑动")
        check(!MenuBarScrollRegion.contains(pointA, display: screenA, windows: [host(1, display: screenA, shown: false), liveB], toggleLength: 26),
              "自动隐藏或全屏下不可见菜单栏不接受滑动")
        check(!MenuBarScrollRegion.contains(CGPoint(x: -600, y: -1150), display: screenA, windows: [liveA], toggleLength: 26),
              "实际菜单栏下方的滚动不触发，即使位于粗筛范围内")
        check(MenuBarScrollRegion.display(at: CGPoint(x: 800, y: 200), displays: [screenB, screenA]) == nil,
              "内容区域滚动在读取原生窗口之前排除")
        let rightScreen = CGRect(x: 1500, y: 0, width: 1500, height: 1000)
        check(!MenuBarScrollRegion.contains(CGPoint(x: 2000, y: 10), display: rightScreen, windows: [liveB], toggleLength: 26),
              "同高度并排屏幕不借用另一屏幕的菜单栏宿主")
        let unrelated = ItemWindow(id: 3, ownerPID: 70, ownerBundleID: "other.app", title: "TuckBar.Toggle", frame: liveA.frame, layer: 25)
        check(!MenuBarScrollRegion.contains(pointA, display: screenA, windows: [unrelated], toggleLength: 26),
              "其他应用的同名窗口不能冒充 TuckBar 菜单栏")
        return passed
    }
}
