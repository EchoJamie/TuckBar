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
                var reads = 0
                _ = try await CollectionTransition.perform(groups: groups, collapsed: target, actual: snapshot(),
                    read: { reads += 1; return snapshot() }, resizeBoundary: resize)
                check(physical == original && closed == target && phases == [target],
                      "原生方案：连续往返只改边界一次，两态没有跨组搬动")
                check(reads == 1, "原生方案：首个完整几何回读即可完成，没有固定稳定等待")
                check(snapshot().filter { ["left", t, "right"].contains($0.id) }.map(\.frame) == anchorBefore,
                      "原生方案：左侧常驻、TuckBar 和右侧常驻不随边界伸缩漂移")
            }
            physical = ["left", b, "h1", "h2", t, "right"]; closed = false; phases = []
            do {
                _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: snapshot(),
                    read: { snapshot() }, resizeBoundary: resize)
                check(false, "不兼容旧布局不能直接加宽")
            } catch { check(phases.isEmpty && !closed, "旧布局含左侧常驻时拒绝误隐藏，不在点击路径自动重排") }
            _ = try await CollectionTransition.perform(groups: groups, collapsed: false, actual: snapshot(),
                read: { snapshot() }, resizeBoundary: resize)
            check(!closed, "中途失败的布局仍可原生展开，恢复入口不依赖排列完成")
            physical = ["h1", "h2", b, "left", t, "right"]; closed = true
            let stale = snapshot()
            var reads = 0
            _ = try await CollectionTransition.perform(groups: groups, collapsed: false, actual: stale,
                read: { reads += 1; return reads == 1 ? stale : snapshot() }, resizeBoundary: resize)
            check(reads == 2 && !closed, "旧离屏快照不能提前确认展开，等待完整新几何")
            do {
                _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: snapshot(),
                    read: { throw CancellationError() }, resizeBoundary: resize)
                check(false, "取消回读不能报告成功")
            } catch { check(true, "取消切换向上返回失败，交由调用方揭开边界保留入口") }
            physical = ["left", b, t, "right"]; closed = false
            let empty = MenuGroups(visible: ["left", t, "right"], hidden: [])
            _ = try await CollectionTransition.perform(groups: empty, collapsed: true, actual: snapshot(), read: { snapshot() },
                resizeBoundary: { value, _ in
                    check(!value, "空收纳组绝不加宽边界把 L 隐藏"); closed = value; return 24
                })
            check(physical == ["left", b, t, "right"], "空收纳切换保留 L 与 T 的原生位置")
        } catch { check(false, "原生切换阶段回归应成功：\(error)") }

        do {
            physical = ["h1", "h2", b, "left", t, "right"]; closed = false
            let indicatorFrame = CGRect(x: snapshot()[0].frame.minX - 42, y: 0, width: 42, height: 24)
            func withIndicator(displaced: Bool = false) -> [MenuItem] {
                var native = snapshot()
                if closed {
                    for index in native.indices where ["h1", "h2", b].contains(native[index].id) { native[index].frame.origin.x -= 42 }
                }
                let frame = displaced ? indicatorFrame.offsetBy(dx: -1000, dy: 0) :
                    (closed ? CGRect(x: native.first { $0.id == b }!.frame.maxX, y: 0, width: 42, height: 24) : indicatorFrame)
                let window = ItemWindow(id: 998, ownerPID: 50, ownerBundleID: "com.apple.controlcenter", title: "AudioVideoModule",
                                        frame: frame, layer: 25, isOnScreen: !displaced)
                let item = MenuItem(id: "privacy-indicator", pid: 50, bundleID: "com.apple.controlcenter", appName: "Control Center",
                                    title: "录制状态", frame: frame, window: window)
                return native + [item]
            }
            let before = withIndicator()
            _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: before,
                read: { withIndicator() }, resizeBoundary: { value, _ in closed = value; return value ? 1024 : 24 })
            check(closed, "系统不可隐藏的录制指示器留在屏幕上时，不要求逐项搬动或恢复分区")
            closed = false
            var reads = 0
            do {
                _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: withIndicator(), read: {
                    reads += 1
                    if reads > 1 { throw CancellationError() }
                    return withIndicator(displaced: true)
                }, resizeBoundary: { value, _ in closed = value; return value ? 1024 : 24 })
                check(false, "不可隐藏指示器被挤出屏幕不能确认成功")
            } catch { check(reads == 2, "系统指示器未留在屏幕上时继续等待回读，不能冒充完成") }
        } catch { check(false, "系统指示器原生豁免回归：\(error)") }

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
        physical = ["h1", "h2", b, "left", t, "right"]

        closed = false
        let fixed = snapshot()
        var overlap = fixed
        overlap[1].frame.origin.x = overlap[0].frame.minX + 8
        var settlement = CollectionLayoutSettlement()
        check(!settlement.observe(overlap, at: 0) && !settlement.observe(overlap, at: 1),
              "即使顺序正确且坐标不再变化，图标仍重叠时也不能进入下一阶段")
        check(!settlement.observe(fixed, at: 2) && !settlement.observe(fixed, at: 2.02) && settlement.observe(fixed, at: 2.06),
              "非重叠坐标需连续稳定 50ms，而不是一次回读即完成")
        var drift = fixed
        settlement = CollectionLayoutSettlement()
        _ = settlement.observe(fixed, at: 0)
        for index in drift.indices { drift[index].frame.origin.x += 0.4 }
        _ = settlement.observe(drift, at: 0.03)
        for index in drift.indices { drift[index].frame.origin.x += 0.4 }
        check(!settlement.observe(drift, at: 0.06), "缓慢累计移动不能用每帧的小误差冒充坐标稳定")

        closed = true
        let before = snapshot()
        closed = false
        let after = snapshot()
        check(CollectionBoundaryGeometry.matches(after, before: before, width: 24), "展开后的边界及左侧图标必须共同完成宽度对应的位移")
        var half = before
        half[physical.firstIndex(of: b)!] = after[physical.firstIndex(of: b)!]
        check(!CollectionBoundaryGeometry.matches(half, before: before, width: 24),
              "边界已变窄但图标还停在旧离屏坐标的混合快照不能通过")
        let shifted = after.map { item -> MenuItem in
            var item = item; item.frame.origin.x -= 30; return item
        }
        check(CollectionBoundaryGeometry.matches(shifted, before: before, width: 24),
              "右侧系统变化造成整条共同平移时仍以锚点核对边界变化")
        physical = [b, "indicator", "left", "h1", "h2", t, "right"]
        closed = false
        let beforeIndicatorGone = snapshot()
        closed = true
        physical.removeAll { $0 == "indicator" }
        check(CollectionBoundaryGeometry.matches(snapshot(), before: beforeIndicatorGone, width: 1024),
              "扩大边界时临时常驻项消失，按其释放的实际空间核对左侧位移")
        do {
            for removed in ["h1", "left", "right"] {
                physical = ["h1", "h2", b, "left", t, "right"]; closed = false
                let before = snapshot()
                _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: before,
                    read: { physical.removeAll { $0 == removed }; return snapshot() },
                    resizeBoundary: { hide, _ in closed = hide; return hide ? 1024 : 24 })
                check(!physical.contains(removed) && closed,
                      "边界伸缩期间 \(removed) 正常消失，不撤销已完成收起")
            }
            physical = ["h1", "h2", b, "left", t, "right"]; closed = false
            let before = snapshot()
            _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: before,
                read: { if !physical.contains("new") { physical.insert("new", at: physical.firstIndex(of: t)!) }; return snapshot() },
                resizeBoundary: { hide, _ in closed = hide; return hide ? 1024 : 24 })
            check(closed && physical.contains("new"), "边界伸缩期间显示区新增图标，按真实新增槽位核对位移")
            physical = [b, "left", t, "right"]
            check(CollectionTransition.needsResize(groups: groups, collapsed: true, actual: snapshot(), boundaryID: b, length: 5000),
                  "最后一个收纳成员消失后需缩回空边界")
            physical.insert("h1", at: 0)
            check(CollectionTransition.needsResize(groups: groups, collapsed: true, actual: snapshot(), boundaryID: b, length: 1),
                  "保存的收纳成员返回时，即使收起标志未变也需重新加宽边界")
            check(!CollectionTransition.needsResize(groups: groups, collapsed: false, actual: snapshot(), boundaryID: b, length: 1),
                  "用户选择展开时成员返回仍保持展开")
            physical = ["h1", "h2", b, "left", t, "right"]; closed = false
            let unknownBefore = snapshot()
            do {
                _ = try await CollectionTransition.perform(groups: groups, collapsed: true, actual: unknownBefore,
                    read: { physical.insert("unknown", at: 0); return snapshot() },
                    resizeBoundary: { hide, _ in closed = hide; return hide ? 1024 : 24 })
                check(false, "未知新增项进入隐藏区不能宣布收起成功")
            } catch ArrangementFailure.observation { check(true, "隐藏区出现未知项时退回观察，不误藏或继续发送手势") }
        } catch { check(false, "成员增减下的边界伸缩：\(error)") }
        return passed
    }
}
