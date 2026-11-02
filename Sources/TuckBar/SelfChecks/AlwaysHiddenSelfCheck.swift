import AppKit

/// In-memory fixtures only: no system preferences, AX reads, or mouse events.
enum AlwaysHiddenSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ value: @autoclosure () -> Bool, _ title: String) {
            guard value() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        let a = MenuGroups.alwaysDividerID, d = MenuGroups.dividerID, t = MenuGroups.toggleID
        let groups = MenuGroups(visible: ["v", t, "r"], hidden: ["h"], alwaysHidden: ["p", "q"])
        let order = ["p", "q", a, "h", d, "v", t, "r"]
        check(groups.nativeOrder(available: Set(order)) == order, "三区共用原生顺序，完全隐藏拥有独立边界")
        let moved = groups.moving("h", to: .before("q"), section: .disabled)!
        check(moved.alwaysHidden == ["p", "h", "q"] && moved.hidden.isEmpty && moved.visible == groups.visible,
              "收纳移入完全隐藏按插入落实，其他成员不变")
        let restored = moved.moving("h", to: .before(d), section: .hidden)
        check(restored == groups, "完全隐藏可移回原收纳组")
        let visible = groups.moving("p", to: .before(t), section: .visible)!
        check(visible.visible == ["v", "p", t, "r"] && visible.alwaysHidden == ["q"], "完全隐藏可移入显示区且保持 TuckBar 排序")
        check(groups.moving("q", to: .before("p"), section: .disabled)?.alwaysHidden == ["q", "p"], "完全隐藏支持内部插入排序")
        check(groups.moving(t, to: .before(a), section: .disabled) == nil && groups.moving(a, to: .before("v"), section: .visible) == nil,
              "主按钮与内部边界不能进入隐藏组")
        let dedup = MenuGroups(visible: ["p", t, a], hidden: ["p", "h", a], alwaysHidden: ["p", "p", t, d, a])
        check(dedup.alwaysHidden == ["p"] && dedup.hidden == ["h"] && dedup.visible == [t], "三区成员去重且排除内部控件")
        var widths: [String: CGFloat] = [a: 11, d: 11]
        func snapshot(_ ids: [String] = order) -> [MenuItem] {
            var edge: CGFloat = 1600
            return ids.reversed().map { id in
                let width = widths[id] ?? 28
                edge -= width
                return MenuItem(id: id, pid: 1, bundleID: "fixture", appName: id, title: id,
                                frame: CGRect(x: edge, y: 0, width: width, height: 24), axIdentifier: id)
            }.reversed()
        }
        let initial = snapshot()
        let saved = groups.saved(items: initial, preserving: ["alwaysHidden": ["fixture:offline", "fixture:p", "fixture:q"]])
        check(saved["alwaysHidden"] == ["fixture:offline", "fixture:p", "fixture:q"], "完全隐藏持久保存并保留离线成员")
        let fresh = MenuGroups.initial(items: initial, divider: initial.first { $0.id == d }!, toggle: initial.first { $0.id == t }!, saved: saved)
        check(fresh == groups, "重新读取原生图标恢复三区归属")
        let newItems = snapshot(["p", "q", a, "h", d, "new", "v", t, "r"])
        let updated = groups.includingNewItems(newItems, divider: newItems.first { $0.id == d }!, toggle: newItems.first { $0.id == t }!, saved: saved)
        check(updated.alwaysHidden == groups.alwaysHidden && updated.hidden == groups.hidden && updated.visible == ["new", "v", t, "r"],
              "新图标保留系统位置，只加入显示组，不重复添加 TuckBar")
        do {
            try CollectionTransition.validateNative(groups: groups, actual: initial)
            check(true, "三组边界可验证真实归属")
            let hidden = try await CollectionTimingSelfCheck.resizeFixture(groups: groups, collapsed: true, actual: initial, boundaryID: a,
                read: { snapshot() }, resizeBoundary: { flag, _ in widths[a] = flag ? 5010 : 11; return widths[a]! })
            check(hidden.first { $0.id == "p" }!.frame.maxX < 0 && hidden.first { $0.id == "h" }!.frame == initial.first { $0.id == "h" }!.frame,
                  "完全隐藏仅推出自己的成员，普通收纳及显示项位置不变")
            let tucked = try await CollectionTimingSelfCheck.resizeFixture(groups: groups, collapsed: true, actual: hidden,
                read: { snapshot() }, resizeBoundary: { flag, _ in widths[d] = flag ? 5010 : 11; return widths[d]! })
            let shown = try await CollectionTimingSelfCheck.resizeFixture(groups: groups, collapsed: false, actual: tucked,
                read: { snapshot() }, resizeBoundary: { flag, _ in widths[d] = flag ? 5010 : 11; return widths[d]! })
            check(widths[a] == 5010 && shown.first { $0.id == "q" }!.frame.maxX < 0 && shown.first { $0.id == "h" }!.frame.minX > 0,
                  "普通收纳往返只改变原边界，完全隐藏仍在屏幕外")
            let editor = try await CollectionTimingSelfCheck.resizeFixture(groups: groups, collapsed: false, actual: shown, boundaryID: a,
                read: { snapshot() }, resizeBoundary: { flag, _ in widths[a] = flag ? 5010 : 11; return widths[a]! })
            check(PreviewGeometry.sameLayout(editor, initial), "整理时展开完全隐藏，恢复原位置供预览和拖放")
        } catch { check(false, "独立边界往返：\(error)") }
        do {
            try CollectionTransition.validateNative(groups: groups, actual: snapshot(["p", "v", "q", a, "h", d, t, "r"]))
            check(false, "不得隐藏误入边界左侧的显示成员")
        } catch { check(true, "拒绝误藏常驻项，要求明确恢复") }
        do {
            try CollectionTransition.validateNative(groups: groups, actual: snapshot(["p", "q", "h", d, a, "v", t, "r"]))
            check(false, "不能接受反向边界")
        } catch { check(true, "拒绝两个边界次序颠倒") }
        let empty = MenuGroups(visible: ["v", t, "r"], hidden: ["h"])
        do {
            let initial = snapshot([a, "h", d, "v", t, "r"])
            var widened = false
            _ = try await CollectionTimingSelfCheck.resizeFixture(groups: empty, collapsed: true, actual: initial, boundaryID: a,
                read: { initial }, resizeBoundary: { flag, _ in widened = flag; return 11 })
            check(!widened, "空完全隐藏组不扩大边界")
        } catch { check(false, "空组边界：\(error)") }
        do {
            widths = [a: 11, d: 11]
            let absent = snapshot([a, "h", d, "v", t, "r"])
            let record = empty.saved(items: absent, preserving: ["hidden": ["fixture:returning"]])
            let arrivalOrder = ["returning", a, "h", d, "new-visible", "v", t, "r"]
            let arrival = snapshot(arrivalOrder)
            let live = empty.includingNewItems(arrival, divider: arrival.first { $0.id == d }!,
                                               toggle: arrival.first { $0.id == t }!, saved: record)
            check(live.hidden == ["returning", "h"] && live.visible.contains("new-visible") && live.alwaysHidden.isEmpty,
                  "离线收纳应用回来按记录归组，全新显示项保持默认位置")
            var current = arrival
            var changes: [String] = []
            for _ in 0..<3 {
                let tucked = try await CollectionTimingSelfCheck.resizeFixture(groups: live, collapsed: true, actual: current,
                    read: { snapshot(arrivalOrder) }, resizeBoundary: { hide, _ in
                        changes.append(d); widths[d] = hide ? 5010 : 11; return widths[d]!
                    })
                check(tucked.first { $0.id == "returning" }!.frame.maxX < 0 &&
                      tucked.first { $0.id == "v" }!.frame == arrival.first { $0.id == "v" }!.frame,
                      "空完全隐藏边界左侧的回归成员正常收起且显示项不动")
                current = try await CollectionTimingSelfCheck.resizeFixture(groups: live, collapsed: false, actual: tucked,
                    read: { snapshot(arrivalOrder) }, resizeBoundary: { hide, _ in
                        changes.append(d); widths[d] = hide ? 5010 : 11; return widths[d]!
                    })
            }
            check(changes == Array(repeating: d, count: 6) && PreviewGeometry.sameLayout(current, arrival) && widths[a] == 11,
                  "应用出现后三轮往返只改普通边界宽度，不移动应用或空边界")
            let plain = ["returning", "h", d, "new-visible", "v", t, "r"]
            for position in 0...plain.count {
                var order = plain; order.insert(a, at: position)
                try CollectionTransition.validateNative(groups: live, actual: snapshot(order))
            }
            check(true, "空完全隐藏边界的八种位置均不阻断合法普通收纳")
            let offlineAlways = MenuGroups(visible: live.visible, hidden: live.hidden, alwaysHidden: ["offline-always"])
            try CollectionTransition.validateNative(groups: offlineAlways, actual: arrival)
            check(offlineAlways.alwaysHidden == ["offline-always"], "完全隐藏成员离线时边界暂时无作用，但仍保留其归属")
            do {
                let wrongVisible = snapshot(["new-visible", "returning", a, "h", d, "v", t, "r"])
                try CollectionTransition.validateNative(groups: live, actual: wrongVisible)
                check(false, "空边界豁免不能放过误藏显示成员")
            } catch ArrangementFailure.layout { check(true, "仍拒绝把真实显示项藏入普通收纳") }
            do {
                let occupied = MenuGroups(visible: live.visible, hidden: live.hidden, alwaysHidden: ["private"])
                try CollectionTransition.validateNative(groups: occupied, actual: snapshot(["returning", "private", a, "h", d, "new-visible", "v", t, "r"]))
                check(false, "有成员的完全隐藏边界仍需保护普通组")
            } catch ArrangementFailure.layout { check(true, "完全隐藏实际有成员时仍拒绝误藏普通收纳成员") }
            var hideEmpty = true
            let invalid = snapshot(["new-visible", "returning", a, "h", d, "v", t, "r"])
            _ = try await CollectionTimingSelfCheck.resizeFixture(groups: live, collapsed: true, actual: invalid, boundaryID: a,
                read: { invalid }, resizeBoundary: { hide, _ in hideEmpty = hide; return 11 })
            check(!hideEmpty, "其他分区待恢复时仍可保持空边界展开，不重复触发无关校验")
        } catch { check(false, "应用图标出现后的空边界回归：\(error)") }
        // A failed/cancelled gesture must not commit the proposed membership.
        let proposed = groups.moving("h", to: .before(a), section: .disabled)!
        do {
            let actual = snapshot()
            _ = try await ArrangementTransaction.applySingle(expected: proposed.nativeOrder(available: Set(order)),
                first: ArrangementStep(sourceID: "h", placement: .before(a)), actual: actual,
                read: { actual }, move: { _, _, _ in throw CancellationError() })
            check(false, "取消应返回失败")
        } catch {
            check(groups.hidden == ["h"] && groups.alwaysHidden == ["p", "q"], "跨入完全隐藏取消后保留旧归属")
        }
        func host(_ id: CGWindowID, _ title: String, _ x: CGFloat, _ width: CGFloat, shown: Bool = true) -> ItemWindow {
            ItemWindow(id: id, ownerPID: 4, ownerBundleID: "com.apple.controlcenter", title: title,
                       frame: CGRect(x: x, y: 0, width: width, height: 30), layer: 25, isOnScreen: shown)
        }
        let named = [host(1, "TuckBar.AlwaysHidden", 200, 11), host(2, "TuckBar.Divider", 300, 11), host(3, "TuckBar.Toggle", 400, 36)]
        let resolved = StatusItemHosting.resolve(windows: named, toggleLength: 26, dividerLength: 1, alwaysDividerLength: 1)
        check(resolved[a]?.id == 1 && resolved[d]?.id == 2 && resolved[t]?.id == 3, "两个同宽边界按独立名称匹配，不混淆")
        let proxies = named.map { host($0.id, "local.tuckbar.preview", $0.frame.minX, $0.frame.width) }
        let proxyHosts = StatusItemHosting.resolve(windows: proxies, toggleLength: 26, dividerLength: 1, alwaysDividerLength: 1)
        check(proxyHosts[a]?.id == 1 && proxyHosts[d]?.id == 2, "匿名双边界代理按原生顺序识别")
        let wide = [host(1, "local.tuckbar.preview", -9798, 5010, shown: false), host(2, "local.tuckbar.preview", -4699, 5010, shown: false), proxies[2]]
        let retained = StatusItemHosting.resolve(windows: wide, toggleLength: 26, dividerLength: 5000,
            previousDivider: proxyHosts[d], alwaysDividerLength: 5000, previousAlwaysDivider: proxyHosts[a])
        check(retained[a]?.id == 1 && retained[d]?.id == 2, "两组同时隐藏时保留各自宿主身份")
        let ambiguous = StatusItemHosting.resolve(windows: proxies + [host(4, "local.tuckbar.preview", 250, 11)],
            toggleLength: 26, dividerLength: 1, alwaysDividerLength: 1)
        check(ambiguous[a] == nil && ambiguous[d] == nil, "额外匿名边界导致歧义时不猜测")
        return passed
    }
}
