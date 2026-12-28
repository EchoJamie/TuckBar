import AppKit
import ApplicationServices

enum SelfCheck {
    @MainActor static func run() async {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fputs("FAIL: \(label)\n", stderr); exit(1) }
            passed += 1
            print("PASS: \(label)")
        }
        func item(_ id: String, x: CGFloat, y: CGFloat = 0, bundle: String = "test.app") -> MenuItem {
            MenuItem(id: id, pid: 1, bundleID: bundle, appName: id, title: id, frame: CGRect(x: x, y: y, width: 24, height: 24), axIdentifier: id)
        }
        let a = item("a", x: 100), b = item("b", x: 130), c = item("c", x: 160)
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        check(LayoutRules.ordered([c, a, b]).map(\.id) == ["a", "b", "c"], "顺序来自真实横坐标")
        check(LayoutRules.verified(sourceID: "b", placement: .before("c"), items: [c, a, b]), "移动到目标紧邻左侧")
        check(LayoutRules.verified(sourceID: "b", placement: .after("a"), items: [c, a, b]), "移动到目标紧邻右侧")
        check(!LayoutRules.verified(sourceID: "a", placement: .before("c"), items: [a, b, c]), "没有紧邻目标不得误报成功")
        check(!LayoutRules.verified(sourceID: "missing", placement: .before("c"), items: [a, c]), "图标消失不得误报成功")
        check(!LayoutRules.verified(sourceID: "a", placement: .before("missing"), items: [a]), "目标消失不得误报成功")
        check(LayoutRules.validate(source: a, target: b, display: screen) == nil, "同一屏幕可移动")
        check(LayoutRules.validate(source: a, target: a, display: screen) != nil, "拒绝移动到自己")
        check(LayoutRules.validate(source: a, target: item("other", x: 150, y: 900), display: screen) != nil, "拒绝跨屏幕拖动")
        check(LayoutRules.validate(source: item("off", x: -100), target: b, display: screen) != nil, "拒绝屏幕外拖动")
        check(LayoutRules.validate(source: item("clock", x: 100, bundle: "com.apple.controlcenter"), target: b, display: screen) != nil, "固定位置的时钟仅展示")
        let second = CGRect(x: -1000, y: 0, width: 1000, height: 800)
        check(LayoutRules.validate(source: item("left1", x: -900), target: item("left2", x: -800), display: second) == nil, "正确处理左侧外接显示器的负坐标")
        func flow(_ trusted: Bool, _ conflicts: Bool, _ wants: Bool = true) -> SetupFlow {
            SetupFlow(trusted: trusted, screenCaptureTrusted: trusted, hasConflicts: conflicts, wantsManagement: wants)
        }
        check(flow(false, false).stage == .permission && !flow(false, false).shouldManage,
              "首次未授权停留在授权页且不能启用")
        check(flow(false, true).stage == .permission && !flow(false, true).shouldManage,
              "权限与冲突同时缺失时授权优先")
        check(flow(true, true).stage == .conflict && !flow(true, true).shouldManage,
              "授权后仍有冲突不能进入整理")
        check(flow(true, false).stage == .arrangement && flow(true, false).shouldManage,
              "授权且无冲突自动进入整理并启用")
        let sequence = [flow(false, true), flow(true, true), flow(true, false), flow(false, false), flow(true, false)]
        check(sequence.map(\.stage) == [.permission, .conflict, .arrangement, .permission, .arrangement],
              "授权后检查冲突并支持撤权返回和重新授权")
        check(sequence.map(\.shouldManage) == [false, false, true, false, true],
              "页面变化与管理启停使用同一道门槛")
        let conflictReturn = [flow(true, false), flow(true, true), flow(true, false)]
        check(conflictReturn.map(\.shouldManage) == [true, false, true],
              "运行中新冲突暂停并在冲突消失后恢复")
        let paused = [flow(true, false, false), flow(false, false, false), flow(true, true, false), flow(true, false, false)]
        check(paused.allSatisfy { !$0.shouldManage }, "手动暂停不被权限或冲突轮询自动恢复")
        check(flow(false, false, false).stage == .permission, "手动暂停也不能绕过授权页")
        let axOnly = SetupFlow(trusted: true, screenCaptureTrusted: false, hasConflicts: false, wantsManagement: true)
        let captureOnly = SetupFlow(trusted: false, screenCaptureTrusted: true, hasConflicts: false, wantsManagement: true)
        check(axOnly.stage == .permission && !axOnly.shouldManage, "仅辅助功能授权不得进入实景整理")
        check(captureOnly.stage == .permission && !captureOnly.shouldManage, "仅屏幕录制授权不得启用移动")
        let control = item("divider", x: 190)
        let geometry = PreviewGeometry.make(items: [a, b, c], controls: [control], display: screen, notch: nil)
        check(geometry?.bounds == CGRect(x: 100, y: 0, width: 114, height: 24), "截图限定图标所在菜单栏范围")
        check(geometry?.localFrame(b.frame) == CGRect(x: 30, y: 0, width: 24, height: 24), "原始大小的坐标转换保留图标尺寸")
        check(PreviewGeometry.make(items: [a], controls: [], display: screen, notch: nil) == nil, "无自身菜单栏锚点时不截图")
        check(PreviewGeometry.make(items: [a], controls: [item("invalid", x: 190, y: 100)], display: screen, notch: nil) == nil,
              "锚点落入桌面时拒绝截图")
        let obscured = PreviewGeometry.make(items: [a, b, item("off", x: -100)], controls: [control], display: screen, notch: b.frame)
        check(obscured?.visibleIDs == ["a"] && obscured?.unavailableCount == 2, "屏幕外和刘海图标不能从整屏截图裁切")
        let negative = PreviewGeometry.make(items: [item("left", x: -900)], controls: [item("divider", x: -800)], display: second, notch: nil)
        check(negative?.bounds == CGRect(x: -900, y: 0, width: 124, height: 24), "外接屏负坐标截图范围正确")
        check(PreviewGeometry.sameLayout([a, b], [b, a]), "扫描返回次序不影响布局稳定判断")
        check(!PreviewGeometry.sameLayout([a, b], [a, item("b", x: 132)]), "目标图标位置变化时拒绝旧预览")
        check(!PreviewGeometry.sameLayout([a, b], [a]), "图标消失时拒绝旧预览")
        check(!PreviewGeometry.sameLayout([a, control], [a, item("divider", x: 200)]), "不可见分区边界变化时拒绝旧预览")
        let alwaysControl = item(MenuGroups.alwaysDividerID, x: 70)
        let toggleControl = item(MenuGroups.toggleID, x: 220)
        let previewImage = NSImage(size: NSSize(width: 174, height: 24))
        let fullPreview = MenuBarPreview(image: previewImage, geometry: geometry!, items: [a, b, c],
                                        controls: [control, toggleControl, alwaysControl], displayID: 1, capturedAt: Date())
        check(fullPreview.validatedImage(for: [c, a, b], controls: [alwaysControl, control, toggleControl]) === previewImage,
              "三区完整边界回读一致时保留间距页整条菜单栏预览")
        check(fullPreview.validatedImage(for: [a, b, c], controls: [control, toggleControl]) == nil,
              "完全隐藏边界消失时拒绝旧整条预览")
        check(fullPreview.validatedImage(for: [a, b, c], controls: [control, toggleControl, item(MenuGroups.alwaysDividerID, x: 60)]) == nil,
              "完全隐藏边界移动时拒绝旧整条预览")
        check(fullPreview.validatedImage(for: [a, item("b", x: 132), c], controls: fullPreview.controls) == nil,
              "实际图标间距变化时拒绝旧整条预览")
        var cached = fullPreview
        check(cached.cacheDescription == nil, "新鲜预览不显示缓存提示")
        cached.markCached()
        check(cached.cacheDescription != nil && cached.cachedIDs.contains(a.id), "暂停或读取失败后常驻说明旧图来自缓存")
        cached.itemImages[a.id] = previewImage
        var replaced = a
        replaced.window = ItemWindow(id: 901, ownerPID: 1, ownerBundleID: "test.app", title: "new",
                                     frame: a.frame, layer: 25)
        check(cached.icon(for: replaced) == nil, "身份对应窗口变化后不能套用旧图缓存")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 114, pixelsHigh: 24, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        let pixels = NSImage(cgImage: bitmap.cgImage!, size: geometry!.bounds.size)
        let oldPreview = MenuBarPreview(image: pixels, geometry: geometry!, items: [a, b, c], controls: [control],
                                        displayID: 1, capturedAt: Date())
        check(oldPreview.icon(for: item("a", x: 800)) != nil,
              "真实坐标先更新时按旧图的采集坐标裁切缓存，不裁错图标或丢失入口")
        passed += CollectionTriggersSelfCheck.run()
        passed += PreferencesSelfCheck.run()
        passed += await LoginItemSelfCheck.run()
        passed += EditorSelfCheck.run()
        passed += ArrangementSelfCheck.run()
        passed += DiscoverySelfCheck.run()
        passed += SystemComponentSelfCheck.run()
        passed += SpacingSelfCheck.run()
        passed += await GroupArrangementSelfCheck.run()
        passed += await CollectionRegionSelfCheck.run()
        passed += await CollectionTimingSelfCheck.run()
        passed += await AlwaysHiddenSelfCheck.run()
        passed += await BoundaryRepairSelfCheck.run()
        passed += await MenuMembershipSelfCheck.run()
        passed += await PreviewRequestSelfCheck.run()
        print("\(passed) checks passed. These checks do not post events or change the menu bar.")
    }
}

enum Diagnostics {
    static func run() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unbundled"
        print("\(BrandAssets.applicationName) \(version) (\(build))")
        print("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("Accessibility permission: \(AXIsProcessTrusted() ? "granted" : "not granted")")
        print("Brand resource: \(BrandAssets.logoURL.path)")
        print("Brand image loaded: \(BrandAssets.logo.size.width > 0 && BrandAssets.logo.size.height > 0)")
        print("No permission prompt, menu bar items, or synthetic events were created.")
    }
}
