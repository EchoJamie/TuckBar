import AppKit

enum SystemComponentSelfCheck {
    static func run() -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            guard condition() else { fputs("FAIL: \(name)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(name)")
        }
        let mac26 = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
        let mac15 = OperatingSystemVersion(majorVersion: 15, minorVersion: 6, patchVersion: 0)
        let beforeMusicChange = OperatingSystemVersion(majorVersion: 15, minorVersion: 3, patchVersion: 1)
        let musicChange = OperatingSystemVersion(majorVersion: 15, minorVersion: 3, patchVersion: 2)
        let movable = MenuItemCapabilities(canMove: true, canHide: true)
        let fixed = MenuItemCapabilities(canMove: false, canHide: false)
        let cannotHide = MenuItemCapabilities(canMove: true, canHide: false)
        func item(id: String = "test", x: CGFloat = 100, bundle: String = "com.apple.controlcenter", ax: String? = nil, native: String? = nil, title: String = "控制中心") -> MenuItem {
            var item = MenuItem(id: id, pid: 10, bundleID: bundle, appName: "控制中心", title: title,
                                frame: CGRect(x: x, y: 0, width: 24, height: 24), axIdentifier: ax)
            if let native {
                item.window = ItemWindow(id: 99, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: native, frame: item.frame, layer: 25)
            }
            return item
        }
        let wifi = item(ax: "com.apple.controlcenter.WiFi", native: "WiFi")
        check(wifi.canMove && wifi.canHide, "已识别 Wi-Fi 不受备用名称控制中心误伤")
        let target = item(id: "target", x: 160, ax: "Bluetooth")
        check(LayoutRules.validate(source: wifi, target: target, display: CGRect(x: 0, y: 0, width: 1000, height: 800)) == nil,
              "名称误判修复贯穿实际移动前校验")
        check(item(ax: "Bluetooth").canMove, "没有截图窗口时用 AX 标识识别普通系统组件")
        check(item(ax: "com.apple.controlcenter.WiFi", native: "Control Center").canMove,
              "通用窗口名称不覆盖具体 AX 标识")
        check(item(ax: "Clock", native: "WiFi").canMove, "已确认原生窗口标识优先于 AX 备用标识")
        check(item(ax: "WiFi", native: "Clock").canMove == false, "原生时钟窗口不会被较弱的标识放开")
        check(item(title: "控制中心").canMove && item(title: "Clock").canMove,
              "仅显示名称不能把身份未知的图标判为固定组件")
        check(item(native: "BentoBox-0").capabilities == fixed, "macOS 26 控制中心主按钮单独识别")
        check(item(native: "BentoBox-1").capabilities == movable && item(native: "BentoBox-12").capabilities == movable,
              "其他 BentoBox 模块不会被主按钮规则误伤")
        check(item(native: "BentoBox").capabilities == fixed, "旧系统控制中心原生标识仍被正确识别")
        check(item(bundle: "com.apple.otherapp", ax: "Clock", native: "Clock").capabilities == movable,
              "限制同时匹配具体命名空间和组件标识")
        check(item(bundle: "third.party.app", native: "Clock").capabilities == movable,
              "Control Center 托管不改变已知第三方应用身份")
        check(item(bundle: "", native: "WiFi").capabilities == movable && item(bundle: "", native: "BentoBox-0").capabilities == fixed,
              "没有 AX 源应用时依据已确认宿主和原生组件标识判断")
        check(!item(ax: "com.apple.menuextra.Clock", title: "2026年9月7日").canMove,
              "时钟的本地化日期文本不影响系统身份判断")
        let siri = item(bundle: "com.apple.systemuiserver", ax: "Siri")
        check(SystemComponentPolicy.capabilities(for: siri, on: mac15) == fixed, "旧版本 Siri 保留固定位置规则")
        check(SystemComponentPolicy.capabilities(for: siri, on: mac26) == movable, "macOS 26 Siri 允许移动和收起")
        let music = item(native: "MusicRecognition")
        check(SystemComponentPolicy.capabilities(for: music, on: beforeMusicChange) == cannotHide, "音乐识别在旧版本只允许排序")
        check(SystemComponentPolicy.capabilities(for: music, on: musicChange) == movable &&
              SystemComponentPolicy.capabilities(for: music, on: mac26) == movable, "音乐识别从 15.3.2 起允许收起")
        check(item(native: "AudioVideoModule").capabilities == cannotHide && item(native: "FaceTime").capabilities == cannotHide,
              "放开普通系统组件后仍保留录制状态的不可收起规则")
        check(item(bundle: "com.apple.screencaptureui", ax: "Item-0").capabilities == cannotHide,
              "系统截图工具的录制状态按具体组件识别")
        check(item(native: "com.meituan.imeituan.liveActivity").capabilities == fixed &&
              item(ax: "com.example.delivery.liveActivity").capabilities == fixed,
              "实时活动按系统组件类型识别，不作为可持久整理的普通图标")
        check(item(ax: "com.meituan.imeituan.liveActivity", native: "Item-23").capabilities == fixed,
              "现场实时活动的通用 Item-23 窗口名不能覆盖具体 AX 组件身份")
        let activity = item(id: "live", ax: "com.meituan.imeituan.liveActivity", native: "Item-23")
        let hidden = item(id: "hidden", x: 0, bundle: "third.party.app", ax: "Item-0")
        let divider = item(id: MenuGroups.dividerID, x: 50, bundle: "local.tuckbar.preview")
        let toggle = item(id: MenuGroups.toggleID, x: 150, bundle: "local.tuckbar.preview")
        let restored = MenuGroups.initial(items: [activity, hidden, divider, toggle], divider: divider, toggle: toggle,
            saved: ["hidden": ["com.apple.controlcenter:com.meituan.imeituan.liveActivity", "third.party.app:Item-0"]])
        check(restored.visible.contains(activity.id) && !restored.hidden.contains(activity.id) && restored.hidden.contains(hidden.id),
              "重新读取时实时活动归显示区，错误收纳记录不覆盖固定能力，其他已存收纳成员保留")
        check(item(ax: "com.apple.menuextra.audiovideo", native: "Item-7").capabilities == cannotHide &&
              item(ax: "com.apple.menuextra.clock", native: "Item-9").capabilities == fixed,
              "通用宿主窗口名不覆盖录制状态与时钟的具体身份")
        check(item(native: "Item-23").capabilities == movable &&
              item(ax: "WiFi", native: "Item-23").capabilities == movable,
              "通用编号本身不限制普通或尚未识别的组件")
        check(item(bundle: "third.party.app", native: "com.example.liveActivity").capabilities == movable,
              "已确认来源的第三方普通图标不因同名宿主被限制")
        check(item(native: "com.apple.menuextra.audiovideo").capabilities == cannotHide,
              "当前系统的录制状态标识保留不可隐藏保护")
        return passed
    }
}
