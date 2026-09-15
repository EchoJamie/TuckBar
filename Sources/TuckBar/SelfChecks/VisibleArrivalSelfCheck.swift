import AppKit

/// Window/order fixtures only; the move closure never posts native events.
enum VisibleArrivalSelfCheck {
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
        let crossed = snapshot(["p", a, "h", "v", d, t, "r"])
        let existing = groups.includingNewItems(crossed, divider: crossed.first { $0.id == d }!,
            toggle: crossed.first { $0.id == t }!, saved: record)
        check(existing.visibleArrivals(in: crossed).isEmpty,
              "已有显示图标被边界越过不冒充新增项，交由边界恢复处理")
        do {
            let steps = try CollectionBoundaryRepair.plan(groups: existing, actual: crossed)
            check(steps?.map(\.sourceID) == [d], "已有显示项错位只需移动收纳边界一次")
            let gone = snapshot(original.filter { $0 != "h" })
            check(groups.visibleArrivals(in: gone).isEmpty, "成员正常消失不生成新增图标移动")
            try CollectionTransition.validateNative(groups: groups, actual: gone)
            check(true, "成员正常消失不破坏其余分区")
        } catch { check(false, "正常成员变化分类：\(error)") }
        // Arrival can occur before either boundary, inside a group, or already visible.
        for position in 0...original.count {
            for tucked in [false, true] {
                widths = [a: tucked ? 5010 : 10, d: tucked ? 5010 : 10]
                var order = original; order.insert("new", at: position)
                let before = snapshot(order)
                let live = groups.includingNewItems(before, divider: before.first { $0.id == d }!,
                    toggle: before.first { $0.id == t }!, saved: record)
                var sources: [String] = []
                do {
                    let result = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: before,
                        read: { snapshot(order) }, move: { source, _, placement in
                            sources.append(source.id)
                            order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                        })
                    try CollectionTransition.validateNative(groups: live, actual: result)
                    check(sources == (position <= original.firstIndex(of: d)! ? ["new"] : []) &&
                          order.filter { $0 != "new" } == original &&
                          order.firstIndex(of: "new")! > order.firstIndex(of: d)! &&
                          live.hidden == groups.hidden && live.alwaysHidden == groups.alwaysHidden,
                          "新图标位置 \(position)，收起 \(tucked)：仅移新图标至显示区，原图标顺序和归属不变")
                    let saved = live.saved(items: result, preserving: record)
                    let restored = MenuGroups.initial(items: result, divider: result.first { $0.id == d }!,
                        toggle: result.first { $0.id == t }!, saved: saved)
                    check(restored.visible.contains("new") && saved["hidden"]!.contains("fixture:offline") &&
                          restored.visibleArrivals(in: result).isEmpty,
                          "新图标到位后持久保存、保留离线成员且不重复移动")
                    // The same production width-only transition must still work after placement.
                    _ = try await CollectionTransition.perform(groups: live, collapsed: true, actual: result,
                        read: { snapshot(order) }, resizeBoundary: { hide, _ in widths[d] = hide ? 5010 : 10; return widths[d]! })
                    let shown = try await CollectionTransition.perform(groups: live, collapsed: false, actual: snapshot(order),
                        read: { snapshot(order) }, resizeBoundary: { hide, _ in widths[d] = hide ? 5010 : 10; return widths[d]! })
                    check(shown.first { $0.id == "new" }!.frame.minX > 0 && widths[a] == (tucked ? 5010 : 10),
                          "新图标处理后收纳往返继续可用，完全隐藏状态保持")
                } catch { check(false, "新图标完整流程：\(error)") }
            }
        }
        widths = [a: 10, d: 10]
        var order = ["new1", "p", a, "new2", "h", d, "v", t, "r"]
        let live = MenuGroups(visible: ["new1", "new2", "v", t, "r"], hidden: ["h"], alwaysHidden: ["p"], pendingVisible: ["new1", "new2"])
        do {
            var moved: [String] = []
            _ = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: snapshot(order),
                read: { snapshot(order) }, move: { source, _, placement in
                    moved.append(source.id); order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                })
            check(order == ["p", a, "h", d, "new1", "new2", "v", t, "r"] && Set(moved) == ["new1", "new2"],
                  "多个新增显示项保持原相对顺序，已收纳项和两条边界不参与移动")
        } catch { check(false, "批量新图标：\(error)") }
        let misplaced = ["new1", "p", a, "h", d, "new2", "v", t, "r"]
        do {
            _ = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: snapshot(misplaced),
                read: { snapshot(misplaced) }, move: { _, _, _ in throw CancellationError() })
            check(false, "取消必须保留待完成位置")
        } catch is CancellationError {
            check(live.visibleArrivals(in: snapshot(misplaced)).map(\.sourceID) == ["new1"],
                  "取消只留下未到位显示项，不丢失其身份或改成收纳")
        } catch { check(false, "取消类型：\(error)") }
        do {
            _ = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: snapshot(misplaced),
                read: { snapshot(misplaced) }, move: { _, _, _ in })
            check(false, "未移动不得冒充新图标到位")
        } catch ArrangementFailure.incomplete { check(true, "回读未确认时不报告成功") }
        catch { check(false, "回读失败类型：\(error)") }
        let pendingRecord = live.saved(items: snapshot(misplaced), preserving: record)
        let reopened = MenuGroups.initial(items: snapshot(misplaced), divider: snapshot(misplaced).first { $0.id == d }!,
            toggle: snapshot(misplaced).first { $0.id == t }!, saved: pendingRecord)
        check(reopened.visibleArrivals(in: snapshot(misplaced)).map(\.sourceID) == ["new1"],
              "未放置的新增项重启后仍保留放置意图，不混同已有错位项")
        let placed = ["p", a, "h", d, "new1", "new2", "v", t, "r"]
        let accepted = reopened.followingNativeOrder(snapshot(placed))
        check(accepted.pendingVisible.isEmpty && accepted.visibleArrivals(in: snapshot(misplaced)).isEmpty,
              "放置成功后清除新增标记，后来边界错位不能再次逐项搬动")
        do {
            order = misplaced
            var moved: [String] = []
            _ = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: snapshot(order),
                read: { snapshot(order) }, move: { source, _, placement in
                    moved.append(source.id)
                    order.removeAll { $0 == "h" }
                    order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                    order.append("right-arrival")
                })
            check(moved == ["new1"] && order.contains("right-arrival") && !order.contains("h"),
                  "放置新增项时其他成员正常消失、右侧新增，不扩大移动范围或报告失败")
            order = misplaced
            moved = []
            _ = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: snapshot(order),
                read: { order.removeAll { $0 == "new1" }; return snapshot(order) },
                move: { source, _, _ in moved.append(source.id) })
            check(moved.isEmpty, "新增项在拾取前消失无需发送手势")
            order = misplaced
            do {
                _ = try await ArrangementTransaction.showVisibleArrivals(groups: live, actual: snapshot(order),
                    read: { snapshot(order) }, move: { source, _, _ in order.removeAll { $0 == source.id } })
                check(false, "已拾取源消失必须停止")
            } catch ArrangementFailure.changed { check(true, "正在移动的源消失仍须停止，不能当成落点成功") }
        } catch { check(false, "新增项期间正常增减：\(error)") }
        return passed
    }
}
