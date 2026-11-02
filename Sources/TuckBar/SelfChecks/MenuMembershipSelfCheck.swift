import AppKit

/// Replaces the old automatic-arrival-move expectations after the user's
/// record-only decision. All geometry and identities are fixtures; no OS writes.
enum MenuMembershipSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ value: @autoclosure () -> Bool, _ title: String) {
            guard value() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        let a = MenuGroups.alwaysDividerID, d = MenuGroups.dividerID, t = MenuGroups.toggleID
        let groups = MenuGroups(visible: ["v", t, "r"], hidden: ["h"], alwaysHidden: ["p"])
        let original = ["p", a, "h", d, "v", t, "r"]
        var widths: [String: CGFloat] = [a: 10, d: 10]
        func snapshot(_ order: [String]) -> [MenuItem] {
            var edge: CGFloat = 1500
            return order.reversed().map { id in
                let width = widths[id] ?? 24
                edge -= width
                return MenuItem(id: id, pid: 1, bundleID: "fixture", appName: id, title: id,
                                frame: CGRect(x: edge, y: 0, width: width, height: 24), axIdentifier: id)
            }.reversed()
        }
        let record = groups.saved(items: snapshot(original), preserving: ["hidden": ["fixture:offline"]])
        for position in 0...original.count {
            for tucked in [false, true] {
                widths = [a: tucked ? 5010 : 10, d: tucked ? 5010 : 10]
                var order = original; order.insert("new", at: position)
                let before = snapshot(order)
                let live = groups.includingNewItems(before, divider: before.first { $0.id == d }!,
                    toggle: before.first { $0.id == t }!, saved: record)
                let expectedAlways = position <= original.firstIndex(of: a)!
                let expectedHidden = !expectedAlways && position <= original.firstIndex(of: d)!
                check(live.alwaysHidden.contains("new") == expectedAlways && live.hidden.contains("new") == expectedHidden &&
                      live.visible.contains("new") == (!expectedAlways && !expectedHidden),
                      "新增位置 \(position)，收起 \(tucked)：按实际分区接纳，不改变物理位置")
                let saved = live.saved(items: before, preserving: record)
                let restored = MenuGroups.initial(items: before, divider: before.first { $0.id == d }!,
                    toggle: before.first { $0.id == t }!, saved: saved)
                check(restored.hidden.filter { $0 != "new" } == groups.hidden &&
                      restored.alwaysHidden.filter { $0 != "new" } == groups.alwaysHidden &&
                      saved["hidden"]!.contains("fixture:offline") && saved["pendingVisible"] == nil,
                      "新增记录持久保存，原分组和离线记录保留，不生成放置任务")
                do {
                    try CollectionTransition.validateNative(groups: live, actual: before)
                    _ = try await CollectionTimingSelfCheck.resizeFixture(groups: live, collapsed: true, actual: before,
                        read: { snapshot(order) }, resizeBoundary: { hide, _ in widths[d] = hide ? 5010 : 10; return widths[d]! })
                    let shown = try await CollectionTimingSelfCheck.resizeFixture(groups: live, collapsed: false, actual: snapshot(order),
                        read: { snapshot(order) }, resizeBoundary: { hide, _ in widths[d] = hide ? 5010 : 10; return widths[d]! })
                    check(LayoutRules.ordered(shown).map(\.id) == order && widths[d] == 10 && widths[a] == (tucked ? 5010 : 10),
                          "新增后只伸缩普通边界即可往返，顺序及完全隐藏状态不变")
                } catch { check(false, "新增记录与原生切换：\(error)") }
            }
        }
        widths = [a: 10, d: 10]
        let gone = snapshot(original.filter { $0 != "h" })
        check(groups.saved(items: gone, preserving: record)["hidden"]!.contains("fixture:h"), "退出只下线，保留原收纳归属")
        let offline = groups.includingNewItems(gone, divider: gone.first { $0.id == d }!,
            toggle: gone.first { $0.id == t }!, saved: record)
        check(!offline.hidden.contains("h") && offline.saved(items: gone, preserving: record)["hidden"]!.contains("fixture:h"),
              "离线不保留过期运行时 ID，组件归属仍持久保留")
        let wpsOrder = snapshot(["new", "h", a, d, "v", t, "r"])
        let ordinaryRecord = ["hidden": ["fixture:h"], "visible": ["fixture:new", "fixture:v", t, "fixture:r"],
                              "pendingVisible": ["fixture:new"]]
        let wps = MenuGroups.initial(items: wpsOrder, divider: wpsOrder.first { $0.id == d }!,
            toggle: wpsOrder.first { $0.id == t }!, saved: ordinaryRecord)
        check(wps.hidden == ["new", "h"] && wps.alwaysHidden.isEmpty &&
              (try? CollectionTransition.validateNative(groups: wps, actual: wpsOrder)) != nil,
              "WPS 现场：空完全隐藏边界夹在收纳成员中，不因新图标激活或误判分区")
        let emptyOrder = snapshot(["new", "v", a, d, t, "r"])
        let empty = MenuGroups.initial(items: emptyOrder, divider: emptyOrder.first { $0.id == d }!,
            toggle: emptyOrder.first { $0.id == t }!, saved: ["visible": ["fixture:v", t, "fixture:r"]])
        check(empty.hidden.isEmpty && empty.alwaysHidden.isEmpty && empty.visible.contains("new") &&
              (try? CollectionTransition.validateNative(groups: empty, actual: emptyOrder)) != nil,
              "空收纳边界位于显示成员内部时，新图标不激活会误藏原成员的区域")
        let crossed = snapshot(["p", a, "h", "v", d, t, "r"])
        let existing = groups.includingNewItems(crossed, divider: crossed.first { $0.id == d }!,
            toggle: crossed.first { $0.id == t }!, saved: record)
        check(existing.visible.contains("v"), "已知图标实际跨区不能覆盖用户原分组")
        do {
            try CollectionTransition.validateNative(groups: existing, actual: crossed)
            check(false, "实际跨区不得报告分区有效")
        } catch ArrangementFailure.layout { check(true, "记录恢复不冒充实际归位") }
        catch { check(false, "跨区分类：\(error)") }
        do {
            // A problem in the ordinary region must not prevent independently
            // keeping the always-hidden region tucked, or revealing the ordinary one.
            let order = crossed.map(\.id)
            _ = try await CollectionTimingSelfCheck.resizeFixture(groups: existing, collapsed: true, actual: snapshot(order), boundaryID: a,
                read: { snapshot(order) }, resizeBoundary: { hide, _ in widths[a] = hide ? 5010 : 10; return widths[a]! })
            _ = try await CollectionTimingSelfCheck.resizeFixture(groups: existing, collapsed: false, actual: snapshot(order),
                read: { snapshot(order) }, resizeBoundary: { hide, _ in widths[d] = hide ? 5010 : 10; return widths[d]! })
            check(widths[a] == 5010 && widths[d] == 10, "普通分区错位不阻断展开，也不牵连完全隐藏组")
            var writes = 0
            do {
                _ = try await CollectionTimingSelfCheck.resizeFixture(groups: existing, collapsed: true, actual: snapshot(order),
                    read: { snapshot(order) }, resizeBoundary: { _, _ in writes += 1; return 5010 })
                check(false, "错位分区不能强行收起")
            } catch ArrangementFailure.layout { check(writes == 0, "会误藏其他成员时拒绝收起，不先修改边界") }
        } catch { check(false, "分区独立切换：\(error)") }
        widths = [a: 10, d: 10]
        let legacy = ["visible": ["fixture:new", "fixture:v", t, "fixture:r"],
                      "hidden": ["fixture:h", "fixture:offline"], "alwaysHidden": ["fixture:p"],
                      "pendingVisible": ["fixture:new", "fixture:offline-arrival"]]
        let newItems = snapshot(["new", "p", a, "h", d, "v", t, "r"])
        let migrated = MenuGroups.initial(items: newItems, divider: newItems.first { $0.id == d }!,
            toggle: newItems.first { $0.id == t }!, saved: legacy)
        let migratedRecord = migrated.saved(items: newItems, preserving: legacy)
        check(migrated.alwaysHidden.contains("new") && migrated.visible.contains("v") && migrated.hidden.contains("h"),
              "旧未放置新增项按实际区域接纳，不覆盖明确分组")
        check(migratedRecord["pendingVisible"] == ["fixture:offline-arrival"] &&
              migratedRecord["alwaysHidden"]!.contains("fixture:new") && !migratedRecord["visible"]!.contains("fixture:new"),
              "消费在线旧放置标记，离线迁移信息保留，不再执行搬运")

        let bundle = "net.fixture.reopened", key = bundle + ":Item-0", hostAlias = "com.apple.controlcenter:" + bundle
        func source(_ id: String, token: String = "Item-0", x: CGFloat = 100, pid: pid_t = 20) -> MenuItem {
            let frame = CGRect(x: x, y: 0, width: 24, height: 24)
            return MenuItem(id: id, pid: pid, bundleID: bundle, appName: "Fixture", title: "Fixture", frame: frame, axIdentifier: token,
                window: ItemWindow(id: UInt32(pid), ownerPID: 699, ownerBundleID: "com.apple.controlcenter", title: bundle, frame: frame, layer: 25))
        }
        let controls = snapshot([a, d, t])
        let divider = controls.first { $0.id == d }!, toggle = controls.first { $0.id == t }!
        let persisted = ["hidden": [key, bundle + ":" + bundle, "other.app:offline"], "visible": [hostAlias, t]]
        let reopened = source("21:Item-0", pid: 21)
        let live = MenuGroups.initial(items: controls + [reopened], divider: divider, toggle: toggle, saved: persisted)
        let canonical = live.saved(items: controls + [reopened], preserving: persisted)
        check(live.hidden == [reopened.id], "进程及窗口改变后按来源身份恢复原收纳组")
        check(canonical["hidden"] == [key, "other.app:offline"] && canonical["visible"] == [t],
              "来源精确记录优先，合并已确认的宿主及旧来源别名，不丢离线成员")
        let crossedSource = source("22:Item-0", x: toggle.frame.maxX + 20, pid: 22)
        let crossRestore = MenuGroups.initial(items: controls + [crossedSource], divider: divider, toggle: toggle, saved: canonical)
        check(crossRestore.hidden == [crossedSource.id] && (try? CollectionTransition.validateNative(groups: crossRestore, actual: controls + [crossedSource])) == nil,
              "重开后真实跨区仍记住原归属，并判定尚未归位")
        var fallback = reopened
        fallback = MenuItem(id: "window:21", pid: 699, bundleID: "", appName: "Host", title: bundle, frame: reopened.frame, window: reopened.window)
        let hostGroups = MenuGroups.initial(items: controls + [fallback], divider: divider, toggle: toggle, saved: canonical)
        check(hostGroups.saved(items: controls + [fallback], preserving: canonical) == canonical,
              "暂时只读到宿主时不新增另一套持久身份，也不清掉原分组")
        let anonymous = MenuItem(id: "host:Item-0", pid: 699, bundleID: "com.apple.controlcenter", appName: "Host", title: "Icon",
            frame: reopened.frame, axIdentifier: "Item-0")
        let anonymousGroups = MenuGroups.initial(items: controls + [anonymous], divider: divider, toggle: toggle, saved: canonical)
        check(anonymousGroups.saved(items: controls + [anonymous], preserving: canonical) == canonical,
              "宿主通用 Item-0 不能成为某个应用图标的持久身份")
        let pair = [reopened, source("second", token: "Item-1", x: 140, pid: 22)]
        let multiple = ["hidden": [key], "visible": [bundle + ":Item-1", hostAlias, t]]
        let multipleGroups = MenuGroups.initial(items: controls + pair, divider: divider, toggle: toggle, saved: multiple)
        let multiSaved = multipleGroups.saved(items: controls + pair, preserving: multiple)
        check(multipleGroups.hidden == [reopened.id] && multipleGroups.visible.contains("second") && multiSaved["visible"]!.contains(hostAlias),
              "同应用多个图标按精确标识分别恢复，不能合并含糊宿主别名")
        let oneOnline = MenuGroups.initial(items: controls + [reopened], divider: divider, toggle: toggle, saved: multiple)
        check(oneOnline.saved(items: controls + [reopened], preserving: multiple)["visible"]!.contains(hostAlias),
              "同应用第二图标离线也不构成合并泛化别名的依据")
        return passed
    }
}
