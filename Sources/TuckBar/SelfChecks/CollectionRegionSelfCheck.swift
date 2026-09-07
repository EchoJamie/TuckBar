import AppKit

enum CollectionRegionSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ value: @autoclosure () -> Bool, _ message: String) {
            guard value() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(message)")
        }
        let b = MenuGroups.dividerID, t = MenuGroups.toggleID
        func items(_ ids: [String]) -> [MenuItem] {
            ids.enumerated().map { index, id in
                MenuItem(id: id, pid: 1, bundleID: id == "Clock" ? "com.apple.controlcenter" : "fixture",
                         appName: id, title: id, frame: CGRect(x: index * 32, y: 0, width: 24, height: 24), axIdentifier: id)
            }
        }
        let folder = MenuGroups(visible: ["left", t, "right-one", "right-two", "Clock"], hidden: ["h1", "h2"])
        for tail in [["right-two", "right-one", "Clock"], ["new-right"], [], ["new-right", "Clock", "right-one"]] {
            do {
                try CollectionTransition.validate(groups: folder, actual: items(["h2", "h1", b, t] + tail))
                check(true, "右侧增删换序及收纳组原生内部换序不影响局部收纳区域")
            } catch { check(false, "收纳区域应允许无关右侧变化") }
        }
        for bad in [["h1", t, b, "h2"], [b, "h1", t, "h2"], ["h1", "h2", b], ["h1", "h1", b, t],
                    ["unknown", "h1", "h2", b, t]] {
            do {
                try CollectionTransition.validate(groups: folder, actual: items(bad))
                check(false, "无效分界不能执行日常切换")
            } catch { check(true, "未知成员进入局部范围或收纳成员越过 TuckBar 时停止") }
        }

        for valid in [["left", b, "h1", "h2", t], ["h1", "h2", b, "left", t], [b, "left", "h1", "h2", t], ["h1", b, "left", "h2", t]] {
            do {
                try CollectionTransition.validate(groups: folder, actual: items(valid))
                check(true, "自由锚点的收起、展开和中间态均可建立收纳计划")
            } catch { check(false, "不得要求 TuckBar 与内部边界相邻") }
        }
        do {
            let expected = ["h1", "h2", b, t, "right-two", "right-one", "unrelated", "Clock"]
            let actual = items(["h1", "h2", b, t, "right-one", "right-two", "unrelated", "Clock"])
            let first = ArrangementStep(sourceID: "right-two", placement: .before("right-one"))
            let scope = try ArrangementTransaction.localScope(expected: expected, actual: actual, first: first)
            check(scope == Set(["h1", "h2", b, t, "right-one", "right-two"]), "右侧拖动只纳入源与目标，不接管其余右侧顺序")
            var physical = actual.map(\.id)
            var moves: [String] = []
            let edited = try await ArrangementTransaction.applyLocal(expected: expected, first: first, read: { items(physical) }, move: { source, _, placement in
                moves.append(source.id)
                physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                physical.removeAll { ["unrelated", "Clock"].contains($0) }
                physical.append("replacement-right")
            })
            check(moves == ["right-two"] && edited.map(\.id) == ["h1", "h2", b, t, "right-two", "right-one", "replacement-right"],
                  "真实编辑事务仅移动指定图标，右侧其他成员增删不触发修复")
            let migration = try ArrangementTransaction.localScope(expected: ["h1", "h2", b, t, "right-one", "Clock"],
                                                                 actual: items([b, "h1", "h2", t, "Clock", "right-one"]), first: nil)
            check(migration == Set(["h1", "h2", b, t]), "旧边界迁移只修复收纳区域，忽略右侧已经改变的顺序")
        } catch { check(false, "局部编辑范围应可建立：\(error)") }
        let withOffline = MenuGroups(visible: [t, "right-one", "offline", "right-two"], hidden: ["h1", "h2"])
        let native = withOffline.followingNativeOrder(items(["h2", "h1", b, t, "right-two", "right-one"]))
        check(native.hidden == ["h2", "h1"] && native.visible == [t, "right-two", "offline", "right-one"],
              "展示顺序跟随原生结果，同时保留离线成员的位置与归属")

        var known = items(["h1", "right-one"])
        let windows = known.enumerated().map { index, item in
            ItemWindow(id: UInt32(index + 1), ownerPID: 1, ownerBundleID: "fixture", title: item.id, frame: item.frame, layer: 25)
        }
        for index in known.indices { known[index].window = windows[index] }
        let newRight = ItemWindow(id: 3, ownerPID: 2, ownerBundleID: "other", title: "new", frame: CGRect(x: 96, y: 0, width: 24, height: 24), layer: 25)
        check(CollectionSnapshot.resolve(items: known, windows: [windows[0], newRight], ignoringChangesRightOf: 24)?.map(\.id) == ["h1"],
              "右侧窗口增删可直接使用快速回读，不遍历所有应用 AX 树")
        let newLeft = ItemWindow(id: 3, ownerPID: 2, ownerBundleID: "other", title: "new", frame: CGRect(x: -32, y: 0, width: 24, height: 24), layer: 25)
        check(CollectionSnapshot.resolve(items: known, windows: windows + [newLeft], ignoringChangesRightOf: 24) == nil,
              "局部区域出现新窗口时仍完整识别身份")
        check(CollectionSnapshot.resolve(items: known, windows: [windows[1]], ignoringChangesRightOf: 24) == nil,
              "局部窗口消失时不以右侧宽松规则掩盖")
        let backdrop = ItemWindow(id: 10, ownerPID: 9, ownerBundleID: "", title: "Menubar", frame: windows[0].frame, layer: Int(CGWindowLevelForKey(.mainMenuWindow)))
        let placeholder = ItemWindow(id: 11, ownerPID: 9, ownerBundleID: "com.apple.controlcenter", title: "", frame: windows[0].frame, layer: 25, isOnScreen: false)
        let visibleAnonymous = ItemWindow(id: 12, ownerPID: 9, ownerBundleID: "com.apple.controlcenter", title: "", frame: windows[0].frame, layer: 25)
        let namedHidden = ItemWindow(id: 13, ownerPID: 9, ownerBundleID: "com.apple.controlcenter", title: "new-item", frame: windows[0].frame, layer: 25, isOnScreen: false)
        check(CollectionSnapshot.candidates(windows: windows + [backdrop, placeholder], items: known) == windows,
              "菜单栏背景和未绑定的匿名离屏占位不触发全应用扫描")
        var anonymousKnown = known
        anonymousKnown[0].window = placeholder
        check(CollectionSnapshot.candidates(windows: [placeholder], items: anonymousKnown) == [placeholder],
              "已识别的匿名收纳窗口始终保留，不能误删真实隐藏成员")
        check(CollectionSnapshot.candidates(windows: [visibleAnonymous, namedHidden], items: known) == [visibleAnonymous, namedHidden],
              "新增可见匿名窗口和命名离屏窗口仍要求识别身份")
        check(CollectionSnapshot.resolve(items: known, windows: [windows[1]], allowingMissing: [known[0].id])?.map(\.id) == [known[1].id],
              "已确认常驻的临时指示器消失时直接移出快照，不重新扫描所有应用")
        check(CollectionSnapshot.resolve(items: known, windows: [windows[0]], allowingMissing: [known[0].id]) == nil,
              "允许常驻项消失不放宽收纳成员的窗口验证")
        return passed
    }
}
