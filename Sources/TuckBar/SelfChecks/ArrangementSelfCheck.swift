import AppKit

enum ArrangementSelfCheck {
    static func run() -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        func item(_ id: String, _ x: CGFloat, bundle: String = "com.apple.controlcenter", title: String? = nil) -> MenuItem {
            MenuItem(id: id, pid: 10, bundleID: bundle, appName: "测试", title: title ?? id,
                     frame: CGRect(x: x, y: 0, width: 24, height: 24), axIdentifier: id)
        }
        func window(_ id: CGWindowID, _ frame: CGRect, pid: pid_t = 50, bundle: String = "com.apple.controlcenter") -> ItemWindow {
            ItemWindow(id: id, ownerPID: pid, ownerBundleID: bundle, title: "WiFi", frame: frame, layer: 25)
        }
        let wifi = item("WiFi", 100), bluetooth = item("Bluetooth", 130), sound = item("Sound", 160)
        check([wifi, bluetooth, sound].allSatisfy(\.canMove), "Wi-Fi、蓝牙和声音不再被整体禁止移动")
        check([wifi, bluetooth, sound].allSatisfy(\.canHide), "普通系统组件允许收起与移回")
        check(!item("Clock", 200).canMove && !item("BentoBox", 230).canMove,
              "仅固定位置的系统组件禁用移动")
        var localizedClock = item("unknown", 200, title: "2026年9月7日")
        localizedClock.axIdentifier = "com.apple.menuextra.Clock"
        check(!localizedClock.canMove, "本地化名称仍通过系统标识识别固定组件")
        let recorder = item("AudioVideoModule", 200)
        check(recorder.canMove && !recorder.canHide, "录制状态组件可以排序但不能收起")
        check(item("Clock", 100, bundle: "third.party.clock").canMove, "第三方同名应用不受系统组件规则影响")
        var source = item("source", -200, bundle: "third.party.app")
        source.window = window(1, source.frame)
        var divider = item("tuckbar.divider", 300, bundle: "local.tuckbar.preview")
        divider.window = window(2, divider.frame, pid: 20, bundle: "local.tuckbar.preview")
        let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
        check(LayoutRules.validate(source: source, target: divider, display: display, windowAddressed: true) == nil,
              "已确认窗口身份的屏幕外图标可移回常驻")
        check(LayoutRules.validate(source: source, target: divider, display: display) != nil,
              "纯坐标方式不能误拖屏幕外图标")
        var unconfirmed = source; unconfirmed.window = nil
        check(LayoutRules.validate(source: unconfirmed, target: divider, display: display, windowAddressed: true) != nil,
              "窗口方式不接受未知窗口")
        let before = [source, divider, wifi]
        check(LayoutRules.section(of: source, divider: divider) == .hidden, "屏幕外图标仍属于收起栏")
        check(LayoutRules.destinationSection(MenuSection.visible.placement, items: before, divider: divider) == .visible,
              "移回常驻定位到边界右侧")
        check(LayoutRules.destinationSection(MenuSection.hidden.placement, items: before, divider: divider) == .hidden,
              "收起定位到边界左侧")
        let movedOut = item("source", 350, bundle: "third.party.app")
        check(LayoutRules.verified(sourceID: "source", placement: MenuSection.visible.placement, items: [source, divider]) == false,
              "仍在收起侧时不能报告移回成功")
        check(LayoutRules.verified(sourceID: "source", placement: MenuSection.visible.placement, items: [divider, movedOut]),
              "读回边界右侧才确认移回常驻")
        check(LayoutRules.verified(sourceID: "source", placement: MenuSection.hidden.placement, items: [source, divider]),
              "读回边界左侧才确认收起")
        var narrowDivider = divider
        narrowDivider = MenuItem(id: divider.id, pid: divider.pid, bundleID: divider.bundleID, appName: divider.appName,
                                 title: divider.title, frame: CGRect(x: 300, y: 0, width: 1, height: 24))
        check(LayoutRules.endpoint(target: narrowDivider, placement: .before(divider.id)).x == 300.25 &&
              LayoutRules.endpoint(target: narrowDivider, placement: .after(divider.id)).x == 300.75,
              "一点宽边界仍使用不同半区的内部落点，不命中相邻窗口共享边缘")
        let adjacentTarget = MenuItem(id: "playing", pid: 1, bundleID: "fixture", appName: "Playing",
                                     title: "Playing", frame: CGRect(x: 808, y: 0, width: 27, height: 30))
        let leftDrop = LayoutRules.endpoint(target: adjacentTarget, placement: .before(adjacentTarget.id))
        let rightDrop = LayoutRules.endpoint(target: adjacentTarget, placement: .after(adjacentTarget.id))
        check(leftDrop.x > 808 && leftDrop.x < adjacentTarget.frame.midX &&
              rightDrop.x < 835 && rightDrop.x > adjacentTarget.frame.midX,
              "相邻菜单项插入落点严格落在目标内部的对应半区")
        let pickedRight = CGRect(x: 835, y: 0, width: 28, height: 30)
        check(LayoutRules.nativeEndpoint(sourceFrame: pickedRight, target: adjacentTarget, placement: .before(adjacentTarget.id)).x == 837,
              "右侧源窗口移除后，向左插入补偿其 28 点槽位，避免多移一位")
        check(LayoutRules.nativeEndpoint(sourceFrame: CGRect(x: 700, y: 0, width: 57, height: 30), target: adjacentTarget,
                                         placement: .after(adjacentTarget.id)).x == rightDrop.x,
              "向右插入的目标不受源槽移除影响，不增加源宽度")
        check(LayoutRules.nativeEndpoint(sourceFrame: CGRect(x: 835, y: 0, width: 313, height: 30), target: adjacentTarget,
                                         placement: .after(adjacentTarget.id)).x == 1147,
              "宽图标向左插入按真实宿主宽度补偿，不使用固定图标尺寸")
        let hosted = window(99, wifi.frame)
        check(ItemWindow.windowID(fromAppKitNumber: 8_589_934_592) == nil,
              "崩溃记录中的超范围窗口编号不会触发整数转换陷阱")
        check(ItemWindow.windowID(fromAppKitNumber: -1) == nil && ItemWindow.windowID(fromAppKitNumber: 0) == nil,
              "未分配窗口编号不用于定向窗口查询")
        check(ItemWindow.windowID(fromAppKitNumber: Int(UInt32.max) + 1) == nil &&
              ItemWindow.windowID(fromAppKitNumber: Int.max) == nil,
              "超出 CGWindowID 上限的编号不会被截断为其他窗口")
        check(ItemWindow.windowID(fromAppKitNumber: 99) == 99 &&
              ItemWindow.windowID(fromAppKitNumber: Int(UInt32.max)) == UInt32.max,
              "有效窗口编号及上限可以无损转换")
        check(ItemWindow.match(wifi, in: [hosted])?.ownerPID == 50, "macOS 26 保留应用身份并匹配 Control Center 托管窗口")
        check(ItemWindow.match(wifi, in: [hosted, window(100, wifi.frame)]) == nil, "重合窗口存在歧义时不选择任意窗口")
        check(ItemWindow.match(wifi, in: [window(101, wifi.frame, pid: 90, bundle: "other.app")]) == nil,
              "相同坐标的无关窗口不会被当成菜单项")
        check(PreviewGeometry.sameArrangement([wifi, bluetooth], [item("WiFi", 110), item("Bluetooth", 140)]),
              "整体平移不使按身份拖动的分区栏失效")
        check(!PreviewGeometry.sameArrangement([wifi, bluetooth], [item("Bluetooth", 110), item("WiFi", 140)]),
              "外部换序后拒绝旧分区目标")
        if let eventSource = CGEventSource(stateID: .hidSystemState),
           let down = WindowGesture.event(type: .leftMouseDown, point: .zero, window: hosted, recipient: hosted.ownerPID, source: eventSource),
           let up = WindowGesture.event(type: .leftMouseUp, point: .zero, window: divider.window!, recipient: hosted.ownerPID, source: eventSource) {
            check(down.flags.contains(.maskCommand) && up.flags.isEmpty, "窗口移动仅在按下时携带 Command")
            check(down.getIntegerValueField(WindowGesture.windowField) == 99 && up.getIntegerValueField(WindowGesture.windowField) == 2,
                  "按下指向来源窗口、抬起指向目标窗口")
            check(up.getIntegerValueField(.eventTargetUnixProcessID) == 50, "抬起仍交给来源窗口托管进程而不是目标应用")
        } else { check(false, "能创建不发送的窗口事件用于字段检查") }
        return passed
    }
}
