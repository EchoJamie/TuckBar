import AppKit

enum CollectionTimingSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ value: @autoclosure () -> Bool, _ message: String) {
            guard value() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(message)")
        }
        let b = MenuGroups.dividerID, t = MenuGroups.toggleID
        let groups = MenuGroups(visible: ["left", t, "right"], hidden: ["h1", "h2"])
        var physical = ["h1", "h2", b, "left", t, "right"]
        var closed = true
        func snapshot() -> [MenuItem] {
            var edge: CGFloat = 1600
            return physical.reversed().map { id in
                let width: CGFloat = id == b && closed ? 1024 : 24
                edge -= width
                defer { edge -= 8 }
                return MenuItem(id: id, pid: 1, bundleID: "fixture", appName: id, title: id,
                                frame: CGRect(x: edge, y: 0, width: width, height: 24))
            }.reversed()
        }
        var phases: [Bool] = []
        func resize(_ value: Bool, _ current: [MenuItem]) -> CGFloat {
            if value {
                let ids = LayoutRules.ordered(current).map(\.id)
                check(Set(ids.prefix(while: { $0 != b })) == Set(groups.hidden),
                      "R04：只有收纳成员位于边界左侧时才允许加宽，不隐藏常驻图标")
            }
            closed = value; phases.append(value)
            return value ? 1024 : 24
        }
        do {
            let original = physical
            let anchorBefore = snapshot().filter { ["left", t, "right"].contains($0.id) }.map(\.frame)
            for target in [false, true, false, true] {
                phases = []
                let before = snapshot()
                try CollectionTransition.apply(groups: groups, collapsed: target, actual: before) { value in
                    _ = resize(value, before)
                }
                check(physical == original && closed == target && phases == [target],
                      "原生切换同步完成一次宽度修改，不等待系统坐标、不搬动成员")
                check(snapshot().filter { ["left", t, "right"].contains($0.id) }.map(\.frame) == anchorBefore,
                      "两态保留显示项与 TuckBar 的相对位置")
            }
            physical = ["left", b, "h1", "h2", t, "right"]; closed = false; phases = []
            do {
                let before = snapshot()
                try CollectionTransition.apply(groups: groups, collapsed: true, actual: before) { value in
                    _ = resize(value, before)
                }
                check(false, "已有显示成员位于隐藏范围内时不能误藏")
            } catch { check(phases.isEmpty && !closed, "误藏保护只拒绝本次收起，不执行宽度修改") }
            try CollectionTransition.apply(groups: groups, collapsed: false, actual: snapshot()) { closed = $0 }
            check(!closed, "分区异常仍可立即展开")
            closed = true
            try CollectionTransition.apply(groups: nil, collapsed: false, actual: []) { closed = $0 }
            check(!closed, "分组和图像尚未读到也能展开，恢复入口不依赖扫描")
            physical = ["left", b, t, "right"]
            let empty = MenuGroups(visible: ["left", t, "right"], hidden: [])
            try CollectionTransition.apply(groups: empty, collapsed: true, actual: snapshot()) { closed = $0 }
            check(!closed, "空收纳边界不误藏现有显示成员")

            // User's 2026-11-02 correction replaces the former global geometry
            // acknowledgement expectations: dynamic neighbours cannot undo show.
            physical = ["h1", "h2", b, "left", t, "right"]; closed = true
            let before = snapshot()
            try CollectionTransition.apply(groups: groups, collapsed: false, actual: before) { closed = $0 }
            var observed = snapshot()
            observed[0].frame = before[0].frame // one stale/offscreen host
            observed.swapAt(1, 3) // order/identity enumeration changes independently
            let activity = MenuItem(id: "live", pid: 2, bundleID: "com.apple.controlcenter", appName: "Activity", title: "Activity",
                frame: CGRect(x: 700, y: 0, width: 141, height: 24), axIdentifier: "com.example.delivery.liveActivity")
            observed.append(activity)
            check(!closed && phases.isEmpty, "实时活动、旧坐标及其他项变化均没有撤回展开的通道")
            let all = observed + [MenuItem(id: MenuGroups.alwaysDividerID, pid: 1, bundleID: "fixture", appName: "a", title: "a",
                frame: CGRect(x: 0, y: 0, width: 1, height: 24))]
            check(CollectionRecovery.accepts(all, canAccept: true), "动态布局和重叠仍可提交已识别记录，不要求全栏稳定")
            physical = [b, "left", t, "right"]; closed = true
            try CollectionTransition.apply(groups: groups, collapsed: true, actual: snapshot()) { closed = $0 }
            check(!closed, "最后一个收纳成员退出后释放空边界")
            physical.insert("h1", at: 0)
            try CollectionTransition.apply(groups: groups, collapsed: true, actual: snapshot()) { closed = $0 }
            check(closed, "已知成员返回仍按用户意图恢复宽度")
            try CollectionTransition.apply(groups: groups, collapsed: false, actual: snapshot()) { closed = $0 }
            check(!closed, "展开意图不会因成员返回而被覆盖")

        } catch { check(false, "原生宽度切换：\(error)") }

        do {
            physical = ["h1", "h2", b, "left", t, "right"]; closed = false
            var activity = MenuItem(id: "live", pid: 65290, bundleID: "com.apple.controlcenter", appName: "Control Center",
                title: "Activity", frame: CGRect(x: 811, y: 0, width: 137, height: 30),
                axIdentifier: "com.meituan.imeituan.liveActivity")
            activity.window = ItemWindow(id: 329585, ownerPID: 65290, ownerBundleID: "com.apple.controlcenter",
                title: "Item-23", frame: activity.frame, layer: 25)
            let actual = snapshot() + [activity, MenuItem(id: MenuGroups.alwaysDividerID, pid: 1,
                bundleID: "fixture", appName: "a", title: "a", frame: CGRect(x: 800, y: 0, width: 1, height: 24))]
            let live = MenuGroups(visible: ["live", "left", t, "right"], hidden: groups.hidden)
            try CollectionTransition.validateNative(groups: live, actual: actual)
            try CollectionTransition.apply(groups: live, collapsed: true, actual: actual) { closed = $0 }
            check(closed, "现场 Item-23 实时活动位于分隔项左侧时，不触发普通显示成员的误藏拦截")
            let plan = try CollectionBoundaryRepair.plan(groups: live, actual: actual)
            check(plan != nil && plan!.allSatisfy { MenuGroups.controlIDs.contains($0.sourceID) },
                  "恢复规划排除现场实时活动，只允许必要的内部边界调整")
        } catch { check(false, "现场实时活动身份贯穿收纳与恢复：\(error)") }

        // R03 target planning remains an audit of the requested result, not the
        // implementation of the native trial. Passing it does NOT satisfy R03.
        // Exhaust all stable interleavings so cancellation recovery cannot rely
        // on one happy path or reverse either group's native order.
        func interleavings(_ left: [String], _ hidden: [String]) -> [[String]] {
            if left.isEmpty { return [hidden] }; if hidden.isEmpty { return [left] }
            return interleavings(Array(left.dropFirst()), hidden).map { [left[0]] + $0 } +
                interleavings(left, Array(hidden.dropFirst())).map { [hidden[0]] + $0 }
        }
        func fixtures(_ ids: [String]) -> [MenuItem] {
            ids.enumerated().map { index, id in
                MenuItem(id: id, pid: 1, bundleID: "fixture", appName: id, title: id,
                         frame: CGRect(x: index * 32, y: 0, width: 24, height: 24))
            }
        }
        var verified = 0
        do {
            for lc in 0...3 {
                for hc in 0...3 {
                    let left = (0..<lc).map { "L\($0)" }, hidden = (0..<hc).map { "H\($0)" }
                    let folder = MenuGroups(visible: left + [t, "R"], hidden: hidden)
                    for sequence in interleavings(left, hidden) {
                        for position in 0...sequence.count {
                            var start = sequence; start.insert(b, at: position); start += [t, "R"]
                            for target in [false, true] {
                                var result = start
                                for step in try CollectionTransition.steps(groups: folder, collapsed: target, actual: fixtures(start)) {
                                    result = ArrangementTransaction.inserting(step.sourceID, at: step.placement, into: result)!
                                    guard result.filter({ left.contains($0) }) == left,
                                          result.filter({ hidden.contains($0) }) == hidden else { throw ArrangementFailure.changed }
                                }
                                var expected: [String]
                                if target && !hidden.isEmpty { expected = hidden + [b] + left }
                                else { expected = left + [b] + hidden }
                                expected += [t, "R"]
                                guard result == expected else { throw ArrangementFailure.incomplete }
                                verified += 1
                            }
                        }
                    }
                }
            }
            check(verified > 500, "R03 需求锚点：规划器仍表达原要求，不能将原生方案的排列冒充目标")
        } catch { check(false, "中间态排列检查失败：\(error)，已验证 \(verified) 个状态") }
        do {
            var bounded = true
            for lc in [0, 1, 3] {
                for hc in [1, 7, 25] {
                    let left = (0..<lc).map { "L\($0)" }, hidden = (0..<hc).map { "H\($0)" }
                    let folder = MenuGroups(visible: left + [t, "R"], hidden: hidden)
                    let expanded = left + [b] + hidden + [t, "R"]
                    let collapsed = hidden + [b] + left + [t, "R"]
                    for (target, start) in [(true, expanded), (false, collapsed)] {
                        let plan = try CollectionTransition.steps(groups: folder, collapsed: target, actual: fixtures(start))
                        bounded = bounded && plan.count <= min(lc, hc) + 1
                    }
                }
            }
            check(bounded, "R03 需求规划器保留最少移动计算；日常原生切换不调用该规划器")
        } catch { check(false, "移动数量回归：\(error)") }
        return passed
    }

    /// The fixture mutates only in-memory width values, then samples its own
    /// model. Production toggling has no post-write read or acknowledgement.
    @MainActor
    static func resizeFixture(groups: MenuGroups, collapsed: Bool, actual: [MenuItem],
                              boundaryID: String = MenuGroups.dividerID,
                              read: () async throws -> [MenuItem],
                              resizeBoundary: (Bool, [MenuItem]) -> CGFloat) async throws -> [MenuItem] {
        try CollectionTransition.apply(groups: groups, collapsed: collapsed, actual: actual, boundaryID: boundaryID) { hide in
            _ = resizeBoundary(hide, actual)
        }
        return try await read()
    }
}
