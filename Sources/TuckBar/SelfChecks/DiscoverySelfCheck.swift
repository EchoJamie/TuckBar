import AppKit

enum DiscoverySelfCheck {
    static func run() -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        func window(_ id: CGWindowID, _ x: CGFloat, _ y: CGFloat = -1692, width: CGFloat = 32, title: String = "WiFi") -> ItemWindow {
            ItemWindow(id: id, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: title,
                       frame: CGRect(x: x, y: y, width: width, height: 30), layer: 25)
        }
        func item(_ id: String, _ frame: CGRect, pid: pid_t = 50, bundle: String = "com.apple.controlcenter") -> MenuItem {
            MenuItem(id: id, pid: pid, bundleID: bundle, appName: "测试", title: id, frame: frame)
        }
        let wifiWindow = window(1, 1544)
        check(window(90, -3500, width: 5010, title: "TuckBar.Divider").hasMenuBarSize,
              "收起后的超宽 TuckBar 边界保留真实宿主窗口，不能被宽度过滤掉")
        check(!window(91, 0, width: 5010, title: "Menubar").hasMenuBarSize,
              "宽度放行仅针对 TuckBar 控件，不混入菜单栏背景")
        let wideDivider = window(92, -3500, width: 5010, title: "TuckBar.Divider")
        let dividerContent = item(MenuGroups.dividerID, CGRect(x: -3495, y: -1688, width: 5000, height: 22), pid: 99, bundle: "local.tuckbar.preview")
        check(ItemWindow.match(dividerContent, in: [wideDivider])?.frame.width == 5010,
              "收起边界回读使用包含系统留白的 5010pt 宿主宽度")
        var wifi = item("wifi", CGRect(x: 1549, y: -1688, width: 22, height: 22))
        check(ItemWindow.match(wifi, in: [wifiWindow])?.id == 1, "双屏现场的 Wi-Fi AX 内容区域匹配完整宿主窗口")
        let switchWindow = window(2, 1387, width: 28, title: "Item-0")
        let switchItem = item("switch", CGRect(x: 1386, y: -1689, width: 30, height: 24), pid: 10, bundle: "third.party")
        check(ItemWindow.match(switchItem, in: [switchWindow])?.id == 2, "AX 略宽于宿主窗口时仍按中心和尺寸差匹配")
        let replica = window(3, 1544, 0)
        check(ItemWindow.match(wifi, in: [replica, wifiWindow])?.id == 1, "另一显示器相同横坐标的副本不混入当前窗口匹配")
        check(ItemWindow.match(wifi, in: [wifiWindow, window(4, 1544)]) == nil, "同位置多个窗口仍拒绝猜测")
        var sourceReplica = window(95, 1387, width: 28, title: "third.party")
        sourceReplica.isOnScreen = false
        check(ItemWindow.match(switchItem, in: [sourceReplica, switchWindow])?.id == switchWindow.id,
              "源 AX 身份与唯一可见宿主共同确认同位置的应用旧副本")
        var anonymousReplica = window(96, 1544, title: "")
        anonymousReplica.isOnScreen = false
        var identifiedWifi = wifi
        identifiedWifi.axIdentifier = "com.apple.controlcenter.WiFi"
        check(ItemWindow.match(identifiedWifi, in: [wifiWindow, anonymousReplica])?.id == wifiWindow.id,
              "系统 AX 组件标识与宿主标题一致时可排除匿名旧副本")
        check(ItemWindow.match(wifi, in: [wifiWindow, anonymousReplica]) == nil,
              "缺少组件身份时不能仅因另一个窗口离屏就猜测真实窗口")
        var nearPlaceholder = window(97, 1548, width: 28, title: "")
        nearPlaceholder.isOnScreen = false
        check(ItemWindow.match(identifiedWifi, in: [wifiWindow, nearPlaceholder])?.id == wifiWindow.id,
              "具体系统组件身份可排除几何容差内的陈旧匿名邻居窗口")
        var nativeWifi = item("native-wifi", wifiWindow.frame, bundle: "")
        nativeWifi.window = wifiWindow
        check(ItemWindow.match(nativeWifi, in: [wifiWindow, nearPlaceholder])?.id == wifiWindow.id,
              "唯一可见且具名的系统窗口保留，不因匿名旧邻居而丢失电池等组件")
        check(ItemWindow.match(wifi, in: [window(5, 1576)]) == nil, "相邻图标不会因放宽内容留白而错误匹配")
        wifi.window = wifiWindow; wifi.frame = wifiWindow.frame
        check(MenuItemDiscovery.merge([wifi], windows: [wifiWindow]).count == 1, "AX 和窗口扫描合并为一个图标")
        var source = item("source", wifiWindow.frame, pid: 10, bundle: "third.party")
        source.window = wifiWindow
        check(MenuItemDiscovery.merge([wifi, source], windows: [wifiWindow]).map(\.id) == ["source"], "源应用和 Control Center 宿主重复暴露时保留源应用")
        check(MenuItemDiscovery.merge([source, wifi], windows: [wifiWindow]).map(\.id) == ["source"], "去重结果不依赖扫描返回顺序")
        let controls = [window(6, 100, title: "TuckBar.Divider"), window(7, 140, title: "TuckBar.Toggle"), window(8, 140, 0, title: "local.tuckbar.preview")]
        check(MenuItemDiscovery.merge([], windows: controls).isEmpty, "两块显示器上的 TuckBar 控件都不作为用户图标")
        let fallback = MenuItemDiscovery.merge([], windows: [wifiWindow])
        check(fallback.count == 1 && fallback.first?.window?.id == 1, "未暴露 AX 的真实系统窗口仍保留")
        check(MenuItemDiscovery.merge([], windows: [wifiWindow, window(9, 1544)]).isEmpty, "窗口补充扫描不引入重合且身份不明的副本")
        check(MenuItemDiscovery.merge([], windows: [window(10, 100, title: "DragPlaceholder")]).isEmpty, "系统拖动占位窗口不显示成图标")
        let stale = item("stale", CGRect(x: 1998, y: -1689, width: 48, height: 24))
        let actual = [window(11, 1991, title: "Item-0"), window(12, 2023, title: "Sound")]
        check(!MenuItemDiscovery.merge([stale], windows: actual).contains { $0.id == "stale" }, "与实际窗口冲突的陈旧 AX 组件不生成额外图标")
        let unavailable = item("offscreen", CGRect(x: -1000, y: -1689, width: 24, height: 24))
        check(MenuItemDiscovery.merge([unavailable], windows: [wifiWindow]).contains { $0.id == "offscreen" }, "图像和窗口暂缺的离屏项目仍保留移回入口")
        var ghost = window(13, 492, title: "third.party")
        ghost.isOnScreen = false
        check(MenuItemDiscovery.merge([source], windows: [wifiWindow, ghost]).map(\.id) == [source.id], "同一菜单栏上不显示的宿主副本不进入分组排列")
        check(MenuItemDiscovery.removingInactiveReplicas([wifiWindow, ghost], items: [source]) == [wifiWindow], "切换快速读取同样排除已确认的失效副本")
        check(MenuItemDiscovery.merge([], windows: [ghost]).count == 1, "没有真实源图标证据时保留离屏窗口及恢复入口")
        var activeReplica = ghost
        activeReplica.isOnScreen = true
        check(MenuItemDiscovery.merge([source], windows: [wifiWindow, activeReplica]).count == 2, "可见宿主窗口不按失效副本丢弃")
        let otherScreenReplica = ItemWindow(id: 14, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "third.party", frame: CGRect(x: 492, y: 0, width: 32, height: 30), layer: 25, isOnScreen: false)
        check(MenuItemDiscovery.merge([source], windows: [wifiWindow, otherScreenReplica]).count == 2, "另一显示器的副本交由当前屏幕筛选，不跨屏推断失效")
        var offscreenSource = source
        offscreenSource.window?.isOnScreen = false
        check(MenuItemDiscovery.merge([offscreenSource], windows: [offscreenSource.window!, ghost]).map(\.id) == [source.id], "收纳中的真实离屏源图标保留，仅排除对应宿主副本")
        let originalWindow = ItemWindow(id: 600, ownerPID: 1447, ownerBundleID: "com.apple.controlcenter", title: "Item-0",
                                        frame: CGRect(x: 100, y: 0, width: 313, height: 30), layer: 25)
        let movedWindow = ItemWindow(id: 600, ownerPID: 1447, ownerBundleID: "com.apple.controlcenter", title: "Item-0",
                                     frame: CGRect(x: 600, y: 0, width: 313, height: 30), layer: 25)
        let originalItem = MenuItem(id: "source:wide", pid: 9, bundleID: "fixture.wide", appName: "Wide", title: "Wide",
                                    frame: originalWindow.frame, window: originalWindow)
        let identityFallback = MenuItem(id: "window:600", pid: 1447, bundleID: "", appName: "菜单栏组件", title: "Item-0",
                                frame: movedWindow.frame, window: movedWindow)
        let normalized = MenuItemDiscovery.preservingIdentities([identityFallback], known: [originalItem])
        check(normalized[0].id == originalItem.id && normalized[0].pid == 9 && normalized[0].frame == movedWindow.frame,
              "R13：移动后 AX 暂时消失，同一原生窗口保留来源身份与归属并更新坐标")
        var liveReplacement = originalItem
        liveReplacement.window = ItemWindow(id: 601, ownerPID: 1447, ownerBundleID: "com.apple.controlcenter", title: "Item-0",
                                            frame: originalWindow.frame, layer: 25)
        let collision = MenuItemDiscovery.preservingIdentities([liveReplacement, identityFallback], known: [originalItem])
        check(collision.map(\.id) == [originalItem.id, identityFallback.id],
              "来源身份已绑定新窗口时，不把旧窗口回退恢复成重复 ID 导致编辑页崩溃")
        check(MenuItemDiscovery.preservingIdentities([identityFallback, identityFallback], known: [originalItem]).map(\.id) == [identityFallback.id, identityFallback.id],
              "重复原生窗口不能猜测成同一来源身份")
        check(MenuItemDiscovery.preservingIdentities([identityFallback], known: [originalItem, originalItem])[0].id == identityFallback.id,
              "历史窗口匹配不唯一时不沿用旧身份")
        var changed = identityFallback
        changed.window = ItemWindow(id: 600, ownerPID: 999, ownerBundleID: "other", title: "Item-0", frame: movedWindow.frame, layer: 25)
        check(MenuItemDiscovery.preservingIdentities([changed], known: [originalItem])[0].id == identityFallback.id,
              "窗口编号被另一宿主复用时不保留原身份")
        changed.window = ItemWindow(id: 600, ownerPID: 1447, ownerBundleID: "com.apple.controlcenter", title: "Other", frame: movedWindow.frame, layer: 25)
        check(MenuItemDiscovery.preservingIdentities([changed], known: [originalItem])[0].id == identityFallback.id,
              "组件标题改变不能按同窗口编号冒认旧身份")
        changed.window = ItemWindow(id: 600, ownerPID: 1447, ownerBundleID: "com.apple.controlcenter", title: "Item-0", frame: movedWindow.frame.offsetBy(dx: 0, dy: -1692), layer: 25)
        check(MenuItemDiscovery.preservingIdentities([changed], known: [originalItem])[0].id == identityFallback.id,
              "换屏后的窗口不套用旧菜单栏身份快照")
        do {
            let liveToggle = ItemWindow(id: 901, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "local.tuckbar.preview",
                                        frame: CGRect(x: 1200, y: 0, width: 36, height: 30), layer: 25)
            let liveDivider = ItemWindow(id: 902, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "local.tuckbar.preview",
                                         frame: CGRect(x: 800, y: 0, width: 11, height: 30), layer: 25)
            let inactiveToggle = ItemWindow(id: 903, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "local.tuckbar.preview",
                                            frame: CGRect(x: 1800, y: -1722, width: 36, height: 30), layer: 25, isOnScreen: false)
            let inactiveDivider = ItemWindow(id: 904, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "local.tuckbar.preview",
                                             frame: CGRect(x: 1400, y: -1722, width: 11, height: 30), layer: 25, isOnScreen: false)
            let hosts = StatusItemHosting.resolve(windows: [inactiveToggle, inactiveDivider, liveToggle, liveDivider], toggleLength: 26, dividerLength: 1)
            check(hosts[MenuGroups.toggleID]?.id == 901 && hosts[MenuGroups.dividerID]?.id == 902,
                  "双屏自有控件按实际显示宿主定位，不把屏幕上方旧副本当成当前菜单栏")
            let wide = ItemWindow(id: 902, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "local.tuckbar.preview",
                                  frame: CGRect(x: -4199, y: 0, width: 5010, height: 30), layer: 25, isOnScreen: false)
            check(StatusItemHosting.resolve(windows: [inactiveDivider, liveToggle, wide], toggleLength: 26, dividerLength: 1,
                                             previousDivider: wide)[MenuGroups.dividerID]?.id == 902,
                  "收起分隔项离屏且宽度尚未更新时，沿用已验证同栏宿主身份")
            check(StatusItemHosting.resolve(windows: [inactiveToggle, inactiveDivider], toggleLength: 26, dividerLength: 1).isEmpty,
                  "只有失效副本时不冒充当前可见菜单栏")
            let namedToggle = ItemWindow(id: 905, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "TuckBar.Toggle",
                                         frame: CGRect(x: 1800, y: -1692, width: 36, height: 30), layer: 25)
            let namedDivider = ItemWindow(id: 906, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "TuckBar.Divider",
                                          frame: CGRect(x: 1400, y: -1692, width: 11, height: 30), layer: 25)
            let mirrored = StatusItemHosting.resolve(windows: [namedToggle, namedDivider, liveToggle, liveDivider], toggleLength: 26, dividerLength: 1)
            check(mirrored[MenuGroups.toggleID]?.id == 905 && mirrored[MenuGroups.dividerID]?.id == 906,
                  "两屏都显示菜单栏时优先有明确 autosave 名称的原生控件，与 AX 图标所在栏一致")
        }
        do {
            let old = ItemWindow(id: 1200, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "paused.app",
                                 frame: CGRect(x: 100, y: 0, width: 28, height: 30), layer: 25)
            let live = ItemWindow(id: 1200, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "paused.app",
                                  frame: CGRect(x: 300, y: 0, width: 28, height: 30), layer: 25)
            let paused = MenuItem(id: "paused-icon", pid: 77, bundleID: "paused.app", appName: "Paused",
                                  title: "Paused", frame: old.frame, window: old)
            let current = MenuItemDiscovery.preservingIdentities([], known: [paused], windows: [live])
            check(current.count == 1 && current[0].id == paused.id && current[0].frame == live.frame,
                  "暂停应用 AX 缺失时按已验证窗口更新真实位置，保留身份和入口")
            let observation = ScanResult(items: current, timedOutPIDs: [77], windows: [live])
            check(observation.isComplete(known: [paused]), "目标应用暂停不使已核实的窗口数据失效")
            check(ScanResult(items: current, timedOutPIDs: [50], windows: [live]).isComplete(known: [paused]),
                  "宿主 AX 超时不否定独立核实的 WindowServer 窗口身份")
            let newcomer = MenuItem(id: "new", pid: 88, bundleID: "new.app", appName: "New", title: "New",
                                   frame: CGRect(x: 350, y: 0, width: 28, height: 30))
            let combined = MenuItemDiscovery.preservingIdentities([newcomer], known: [paused], windows: [live])
            check(Set(combined.map(\.id)) == [paused.id, newcomer.id],
                  "局部 AX 超时仍接纳其他新图标，不把缺失成员丢掉")
            check(CollectionSnapshot.resolve(items: [paused], windows: [live])?.first?.frame == live.frame,
                  "前台刷新、主动恢复复用的窗口快照不依赖源应用响应")
            let another = MenuItem(id: "second-icon", pid: paused.pid, bundleID: paused.bundleID,
                                   appName: paused.appName, title: "Second", frame: CGRect(x: 150, y: 0, width: 28, height: 30))
            let incomplete = ScanResult(items: current, timedOutPIDs: [77], windows: [live])
            check(!incomplete.isComplete(known: [paused, another]) &&
                  incomplete.unavailableItems(known: [paused, another]).map(\.id) == [another.id],
                  "同应用仅一个图标得到核实，不能掩盖另一个未知身份")
            check(!ScanResult(items: [], timedOutPIDs: [77]).isComplete(known: [paused]),
                  "暂停且原生窗口也不可确认时，仍明确拒绝依赖该身份的移动")
            let renamed = ItemWindow(id: 1200, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "replacement",
                                     frame: live.frame, layer: 25)
            check(MenuItemDiscovery.preservingIdentities([], known: [paused], windows: [renamed]).isEmpty &&
                  CollectionSnapshot.resolve(items: [paused], windows: [renamed]) == nil,
                  "同窗口号改为另一组件时，快速读取与补全都拒绝旧身份")
            check(MenuItemDiscovery.preservingIdentities([], known: [paused], windows: [live, live]).isEmpty,
                  "重复窗口证据不能用于补全暂停应用")
            let replacement = ItemWindow(id: 1201, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "paused.app",
                                         frame: live.frame, layer: 25)
            var reopened = paused
            reopened.window = replacement; reopened.frame = replacement.frame
            let replaced = MenuItemDiscovery.preservingIdentities([reopened], known: [paused], windows: [live, replacement])
            check(replaced.count == 1 && replaced[0].window?.id == replacement.id,
                  "重开后新窗口已占用原身份，不把旧窗口补成第二个图标")
            let replica = ItemWindow(id: 1202, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: paused.bundleID,
                                     frame: old.frame, layer: 25, isOnScreen: false)
            let alias = MenuItem(id: "window:1202", pid: 50, bundleID: "", appName: "菜单栏组件", title: replica.title,
                                 frame: replica.frame, window: replica)
            let withoutReplica = MenuItemDiscovery.preservingIdentities([alias], known: [paused], windows: [live, replica])
            check(withoutReplica.map(\.id) == [paused.id],
                  "补回暂停应用的已核实身份后，继续剔除宿主失效副本，不生成幽灵图标")
        }
        return passed
    }
}
