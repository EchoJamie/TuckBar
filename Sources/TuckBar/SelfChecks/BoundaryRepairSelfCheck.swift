import AppKit

/// Layout and identity fixtures only. Never runs spacing writes or app restarts.
enum BoundaryRepairSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ result: @autoclosure () -> Bool, _ label: String) {
            guard result() else { fputs("FAIL: \(label)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(label)")
        }
        let a = MenuGroups.alwaysDividerID, d = MenuGroups.dividerID, t = MenuGroups.toggleID
        func snapshot(_ ids: [String], generation: Int = 1) -> [MenuItem] {
            ids.enumerated().map { index, id in
                let frame = CGRect(x: 100 + index * 28, y: 0, width: 28, height: 24)
                return MenuItem(id: MenuGroups.controlIDs.contains(id) || generation == 1 ? id : "new-" + id,
                    pid: pid_t(generation), bundleID: "fixture", appName: id, title: id, frame: frame, axIdentifier: id)
            }
        }
        let groups = MenuGroups(visible: ["v", t, "r"], hidden: ["h1", "h2", "h3"])
        var order = ["h1", "h2", a, "h3", d, "v", t, "r"]
        let before = snapshot(order)
        let changing = snapshot(["h1", a, "h2", "h3", d, "v", t, "r"])
        check(CollectionRecovery.accepts(before, canAccept: true), "首次有效记录即可更新，无需等待全栏稳定")
        check(CollectionRecovery.accepts(changing, canAccept: true), "系统位置变化不阻断已识别数据更新")
        check(!CollectionRecovery.accepts(changing, canAccept: false), "用户实际操作期间不并发改写分组")
        check(!CollectionRecovery.accepts(before + [before[0]], canAccept: true), "身份冲突不覆盖持久记录")
        var overlapping = before
        overlapping[1].frame.origin.x = overlapping[0].frame.minX + 4
        check(CollectionRecovery.accepts(overlapping, canAccept: true), "动画或系统动态项重叠不再作为全局采纳门槛")
        do {
            try CollectionTransition.validateNative(groups: groups, actual: before)
            // The old assertion mistook an inert empty boundary for a product
            // constraint. Only a boundary which actually hides members matters.
            check(true, "空完全隐藏边界插入普通收纳组不阻断日常收起")
        } catch { check(false, "空完全隐藏边界不应制造分区错位") }
        do {
            var moved: [String] = []
            let repaired = try await CollectionBoundaryRepair.perform(groups: groups, actual: before,
                read: { snapshot(order) }, move: { source, _, placement in
                    moved.append(source.id)
                    order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                })!
            check(moved == [a], "空完全隐藏边界错位只移动该边界一次")
            check(order.filter { !CollectionBoundaryRepair.boundaryIDs.contains($0) } == before.map(\.id).filter { !CollectionBoundaryRepair.boundaryIDs.contains($0) },
                  "边界恢复保留所有应用图标及 TuckBar 的相对顺序")
            var nativeMoves = 0
            _ = try await CollectionBoundaryRepair.perform(groups: groups, actual: repaired, read: { repaired },
                move: { _, _, _ in nativeMoves += 1 })
            check(nativeMoves == 0, "有效分区不重复移动边界")
            let proposed = groups.moving("h2", to: .before("v"), section: .visible)!
            let after = try await ArrangementTransaction.applySingle(expected: proposed.nativeOrder(available: Set(order)),
                first: ArrangementStep(sourceID: "h2", placement: .before("v")), actual: repaired,
                read: { snapshot(order) }, move: { source, _, placement in
                    order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                })
            try CollectionTransition.validateNative(groups: proposed, actual: after)
            check(order == [a, "h1", "h3", d, "h2", "v", t, "r"], "恢复后单次拖动可跨区且回读真实归属")
        } catch { check(false, "边界恢复与后续拖动：\(error)") }

        // Cover every separator placement without encoding the planner's steps.
        do {
            let groups = MenuGroups(visible: ["v", t, "r"], hidden: ["h"], alwaysHidden: ["p"])
            let applications = ["p", "h", "v", t, "r"]
            var cases = 0
            for first in 0...applications.count {
                var withA = applications; withA.insert(a, at: first)
                for second in 0...withA.count {
                    var physical = withA; physical.insert(d, at: second)
                    var sources: [String] = []
                    let result = try await CollectionBoundaryRepair.perform(groups: groups, actual: snapshot(physical),
                        read: { snapshot(physical) }, move: { source, _, placement in
                            sources.append(source.id)
                            physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                        })
                    guard let result, sources.count <= 2, Set(sources).isSubset(of: [a, d]),
                          physical.filter({ ![a, d].contains($0) }) == applications else { throw ArrangementFailure.incomplete }
                    try CollectionTransition.validateNative(groups: groups, actual: result)
                    cases += 1
                }
            }
            check(cases == 42, "42 种边界插入位置均只修复自身边界，保护三区归属")
            let mixed = try CollectionBoundaryRepair.plan(groups: groups, actual: snapshot(["h", a, "p", d, "v", t, "r"]))
            check(mixed == nil, "应用跨组交错时不能冒充只修边界即可恢复")
            var interleaved = ["h", a, "p", d, "v", t, "r"]
            let restored = try await ArrangementTransaction.applyLocal(expected: groups.nativeOrder(available: Set(interleaved)),
                read: { snapshot(interleaved) }, move: { source, _, placement in
                    interleaved = ArrangementTransaction.inserting(source.id, at: placement, into: interleaved)!
                })
            try CollectionTransition.validateNative(groups: groups, actual: restored)
            check(interleaved == ["p", a, "h", d, "v", t, "r"], "主动恢复使用已有事务处理成员交错，保留显示区顺序")
            let allVisible = MenuGroups(visible: ["v", t, "r"], hidden: [])
            var physical = ["v", d, t, a, "r"]
            let result = try await CollectionBoundaryRepair.perform(groups: allVisible, actual: snapshot(physical),
                read: { snapshot(physical) }, move: { source, _, placement in
                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
            check(result != nil && physical == [a, d, "v", t, "r"], "两组为空时边界修复不会把显示项误归隐藏")
        } catch { check(false, "边界布局覆盖：\(error)") }

        do {
            var moves = 0
            _ = try await CollectionBoundaryRepair.perform(groups: groups, actual: before,
                read: { snapshot(["replacement", "h2", a, "h3", d, "v", t, "r"]) },
                move: { _, _, _ in moves += 1 })
            check(false, "修复期间身份再次变化必须停止")
        } catch ArrangementFailure.changed { check(true, "修复期间图标替换仍拒绝使用失效身份") }
        catch { check(false, "身份变化应报告 changed") }
        do {
            _ = try await CollectionBoundaryRepair.perform(groups: groups, actual: before, read: { before },
                move: { _, _, _ in throw CancellationError() })
            check(false, "取消修复必须停止")
        } catch is CancellationError { check(groups.hidden == ["h1", "h2", "h3"], "取消边界修复不提交任何新分组") }
        catch { check(false, "取消错误透传") }
        do {
            _ = try await CollectionBoundaryRepair.perform(groups: groups, actual: before, read: { before }, move: { _, _, _ in })
            check(false, "系统未移动不得宣告恢复完成")
        } catch ArrangementFailure.incomplete { check(true, "回读未确认边界到位时继续保留恢复入口") }
        catch { check(false, "未移动应报告 incomplete") }

        do {
            var physical = ["h1", "h2", a, "h3", "v", d, t, "r"]
            var moved: [String] = []
            let result = try await CollectionBoundaryRepair.perform(groups: groups, actual: snapshot(physical),
                read: { snapshot(physical) }, move: { source, _, placement in
                    moved.append(source.id)
                    physical.removeAll { $0 == "h2" }
                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                    if !physical.contains("new-right") { physical.append("new-right") }
                })!
            try CollectionTransition.validateNative(groups: groups, actual: result)
            check(moved == [d, a] && !physical.contains("h2") && physical.contains("new-right"),
                  "边界修复期间非目标成员消失、右侧新增，只重读并移动两条边界")
            var interleaved = ["h", a, "p", d, "v", t, "r"]
            let mixed = MenuGroups(visible: ["v", t, "r"], hidden: ["h"], alwaysHidden: ["p"])
            _ = try await ArrangementTransaction.applyLocal(expected: mixed.nativeOrder(available: Set(interleaved)),
                read: { snapshot(interleaved) }, move: { source, _, placement in
                    interleaved.removeAll { $0 == "r" }
                    interleaved = ArrangementTransaction.inserting(source.id, at: placement, into: interleaved)!
                })
            check(interleaved == ["p", a, "h", d, "v", t], "成员交错恢复允许无关成员消失，继续核对存活成员目标排列")
        } catch { check(false, "恢复期间正常成员增减：\(error)") }
        do {
            let members = MenuGroups(visible: ["v", t, "r"], hidden: ["h1", "h2"], alwaysHidden: ["p"])
            var physical = ["p", "h1", a, d, "h2", "v", t, "r"]
            let initial = snapshot(physical)
            var sources: [String] = []
            _ = try await CollectionBoundaryRepair.perform(groups: members, actual: initial,
                read: { physical.removeAll { $0 == "h2" }; return snapshot(physical) },
                move: { source, _, placement in
                    sources.append(source.id)
                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
            check(sources == [a] && !physical.contains("h2"),
                  "拾取前普通成员移除后按新布局重算边界，不执行过期步骤")
        } catch { check(false, "边界步骤重新计算：\(error)") }
        do {
            // The ordinary group is visibly crossed; activating an empty private
            // group must not force a repair of that unrelated region.
            let base = MenuGroups(visible: ["source", "v", t, "r"], hidden: ["h"])
            let proposed = base.moving("source", to: .before(a), section: .disabled)!
            var physical = ["v", "h", d, "source", a, t, "r"]
            var moved: [String] = []
            let prepared = try await CollectionBoundaryRepair.activateEmptySection(groups: base, proposed: proposed,
                sourceID: "source", actual: snapshot(physical), read: { snapshot(physical) },
                move: { source, _, placement in
                    moved.append(source.id)
                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
            check(moved == [a] && physical.filter { $0 != a } == ["v", "h", d, "source", t, "r"],
                  "激活空组只准备本条边界，不要求先恢复普通区错位")
            let plan = try ArrangementTransaction.singleEdit(groups: proposed, actual: prepared,
                sourceID: "source", placement: .before(a))
            let after = try await ArrangementTransaction.applySingle(expected: plan.expected, first: plan.first,
                actual: prepared.filter { !plan.ignored.contains($0.id) }, read: { snapshot(physical) },
                move: { source, _, placement in
                    moved.append(source.id)
                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
            check(moved == [a, "source"] && CollectionTransition.contains("source", in: .disabled, groups: proposed, actual: after),
                  "无关错位仍存在时，空组首个成员按本次落点进入完全隐藏")
            check((try? CollectionTransition.validateNative(groups: proposed, actual: after)) == nil,
                  "局部成功不冒充其他分组已恢复")
            let wrong = snapshot([a, "v", "h", d, "source", t, "r"])
            check(!CollectionTransition.contains("source", in: .disabled, groups: proposed, actual: wrong),
                  "跨区源尚未进入目标范围时不能保存为成功")
            let visible = proposed.moving("source", to: .after(t), section: .visible)!
            check(CollectionTransition.contains("source", in: .visible, groups: visible, actual: snapshot([a, "v", "h", d, t, "source", "r"])),
                  "恢复显示只确认本次源位置，不受另一显示成员错位影响")
        } catch { check(false, "局部空组启用与落点验证：\(error)") }
        let noTimeout = ScanResult(items: before, timedOutPIDs: [])
        check(noTimeout.isComplete(known: before), "完整读取可进入稳定检测")
        check(!ScanResult(items: [], timedOutPIDs: [1]).isComplete(known: before),
              "已有菜单项所属进程读取超时，不能把项目缺失当作退出")
        check(ScanResult(items: before, timedOutPIDs: [999]).isComplete(known: before),
              "无菜单栏项目的其他进程超时不阻塞收纳管理")
        let saved = groups.saved(items: before, preserving: ["hidden": ["fixture:offline"]])
        let replacements = snapshot(["h1", "h2", a, "h3", d, "v", t, "r"], generation: 2)
        let restored = MenuGroups.initial(items: replacements, divider: replacements.first { $0.id == d }!,
                                         toggle: replacements.first { $0.id == t }!, saved: saved)
        check(restored.hidden == ["new-h1", "new-h2", "new-h3"] && restored.alwaysHidden.isEmpty,
              "新进程身份按稳定组件键恢复分组，不按错位边界重新分组")
        check(restored.saved(items: replacements, preserving: saved)["hidden"]?.contains("fixture:offline") == true,
              "新身份同步仍保留离线成员")
        return passed
    }
}
