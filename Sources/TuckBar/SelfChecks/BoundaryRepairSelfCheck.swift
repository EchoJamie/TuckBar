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
        var recovery = CollectionRecovery()
        check(!recovery.observe(needsRepair: true, actual: before, canStart: true), "首次错位读数不直接触发自动拖动")
        let changing = snapshot(["h1", a, "h2", "h3", d, "v", t, "r"])
        check(!recovery.observe(needsRepair: true, actual: changing, canStart: true), "布局仍在变化时等待稳定")
        check(!recovery.observe(needsRepair: true, actual: changing, canStart: false), "用户拖动或菜单打开时不自动恢复")
        check(!recovery.observe(needsRepair: true, actual: changing, canStart: true), "用户操作结束后重新核对稳定性")
        check(recovery.observe(needsRepair: true, actual: changing, canStart: true), "稳定错位自动进入已有恢复事务")
        check(!recovery.observe(needsRepair: true, actual: changing, canStart: true), "恢复失败后轮询不重复自动拖动")
        check(!recovery.observe(needsRepair: true, actual: before, canStart: true), "失败后的部分移动不重新开启自动恢复")
        check(!recovery.observe(needsRepair: false, actual: before, canStart: true), "有效分区只同步并解除本轮失败状态")
        check(!recovery.observe(needsRepair: true, actual: changing, canStart: true) &&
              recovery.observe(needsRepair: true, actual: changing, canStart: true), "恢复有效后发生的新错位可再次自动处理")
        recovery = CollectionRecovery()
        recovery.markAttempted()
        check(!recovery.observe(needsRepair: true, actual: changing, canStart: true) &&
              !recovery.observe(needsRepair: true, actual: changing, canStart: true), "用户取消或手动整理失败后保留手动重试")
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
            check(interleaved == ["p", a, "h", d, "v", t, "r"], "自动恢复复用现有事务处理成员交错，保留显示区顺序")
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
