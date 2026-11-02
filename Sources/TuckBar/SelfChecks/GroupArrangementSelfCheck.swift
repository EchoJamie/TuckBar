import AppKit

enum GroupArrangementSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(title)")
        }
        let divider = MenuGroups.dividerID, toggle = MenuGroups.toggleID
        func items(_ ids: [String]) -> [MenuItem] {
            ids.enumerated().map { index, id in
                MenuItem(id: id, pid: 1, bundleID: ["Clock", "BentoBox-0", "AudioVideoModule"].contains(id) ? "com.apple.controlcenter" : "fixture",
                         appName: id, title: id, frame: CGRect(x: index * 32, y: 0, width: 24, height: 24), axIdentifier: id)
            }
        }
        let native = items(["a", "b", divider, toggle, "music", "sound", "Clock"])
        let groups = MenuGroups.initial(items: native.filter { $0.id != divider && $0.id != toggle },
                                        divider: native[2], toggle: native[3], saved: ["hidden": ["fixture:a", "fixture:b"]])
        check(groups.hidden == ["a", "b"] && groups.visible == [toggle, "music", "sound", "Clock"], "启动保留已保存归属，显示顺序使用实际菜单栏位置")
        let unmanaged = MenuGroups.initial(items: native.filter { $0.id != divider && $0.id != toggle },
                                            divider: native[2], toggle: native[3])
        check(unmanaged.hidden == ["a", "b"] && unmanaged.visible == [toggle, "music", "sound", "Clock"],
              "新规则：未知图标按原生分区记录，不强制纳入显示区")
        let staleSaved = ["visible": ["fixture:sound", toggle, "fixture:music"], "hidden": ["fixture:b", "fixture:a", "fixture:offline"]]
        let synced = MenuGroups.initial(items: native.filter { $0.id != divider && $0.id != toggle },
                                         divider: native[2], toggle: native[3], saved: staleSaved)
        check(synced.visible == [toggle, "music", "sound", "Clock"] && synced.hidden == ["a", "b"],
              "启动同步实际组内顺序，不将保存顺序当作重排指令")
        check(synced.saved(items: native, preserving: staleSaved)["hidden"] == ["fixture:a", "fixture:b", "fixture:offline"],
              "同步记录时保留暂未运行成员的归属")
        let available = Set(native.map(\.id))
        let duplicateGroups = MenuGroups(visible: [toggle, "music", "music", "a"], hidden: ["a", "a", divider, toggle])
        check(duplicateGroups.visible == [toggle, "music"] && duplicateGroups.hidden == ["a"],
              "重复读取或旧记录不产生重复编辑行，也不让同一成员跨两组出现")
        let duplicateRefresh = groups.includingNewItems(native + [native[0]], divider: native[2], toggle: native[3])
        check(Set(duplicateRefresh.visible).count == duplicateRefresh.visible.count && Set(duplicateRefresh.hidden).count == duplicateRefresh.hidden.count,
              "包含重复源项和 TuckBar 的刷新仍只插入一次成员")
        let expanded = [divider, "a", "b", toggle, "music", "sound", "Clock"]
        let collapsed = groups.order(collapsed: true, available: available)
        check(groups.order(collapsed: false, available: available) == expanded, "R03：无左侧常驻时原生展开为 D H T R")
        check(collapsed == ["a", "b", divider, toggle, "music", "sound", "Clock"], "收起前只有收纳组在隐藏边界左侧，网易云仍常驻")
        let appended = groups.moving("sound", to: .before(divider), section: .hidden)!
        check(appended.hidden == ["a", "b", "sound"] && !appended.visible.contains("sound"), "拖入一个图标只增加收纳成员，不挤走最右成员")
        check(appended.hidden.contains("b") && appended.visible == [toggle, "music", "Clock"], "拖入后原收纳区最右图标归属不变")
        let returned = appended.moving("b", to: .after(divider), section: .visible)!
        check(returned.hidden == ["a", "sound"] && returned.visible == ["b", toggle, "music", "Clock"], "移回常驻只改变指定图标并落在 TuckBar 左侧")
        let rightMusic = groups.moving("music", to: .after(toggle), section: .visible)!
        check(rightMusic.order(collapsed: false, available: available) == [divider, "a", "b", toggle, "music", "sound", "Clock"], "以 TuckBar 为目标可把常驻图标放在其右侧")
        check(groups.moving(toggle, to: .before(divider), section: .hidden) == nil && !native[3].canHide, "TuckBar 参照图标不能被收到隐藏区")
        let saved = groups.saved(items: native)
        let expandedNative = items(expanded)
        let restored = MenuGroups.initial(items: expandedNative.filter { $0.id != divider && $0.id != toggle },
                                          divider: expandedNative[0], toggle: expandedNative[3], saved: saved)
        check(restored == groups, "重启按持久分组恢复，不把展开后位于边界右侧的收纳成员改成常驻")
        let withNewItems = items(["music", "a", "b", divider, toggle, "sound", "status-one", "status-two", "Clock"])
        let refreshedGroups = groups.includingNewItems(withNewItems.filter { $0.id != divider && $0.id != toggle },
                                                       divider: withNewItems[3], toggle: withNewItems[4], saved: saved)
        check(refreshedGroups.visible == ["music", toggle, "sound", "status-one", "status-two", "Clock"],
              "新系统状态项保留实际相邻顺序，不追加到固定时钟右侧")
        let restoredWithNewItems = MenuGroups.initial(items: withNewItems.filter { $0.id != divider && $0.id != toggle },
                                                      divider: withNewItems[3], toggle: withNewItems[4], saved: saved)
        check(restoredWithNewItems == refreshedGroups, "启动恢复和运行时加入新组件采用相同的实际位置")
        let withIndicator = items(["AudioVideoModule", "music", "a", "b", divider, toggle, "sound", "Clock"])
        var staleIndicatorOrder = saved
        staleIndicatorOrder["visible", default: []].append("com.apple.controlcenter:AudioVideoModule")
        let indicatorGroups = MenuGroups.initial(items: withIndicator.filter { $0.id != divider && $0.id != toggle },
                                                 divider: withIndicator[4], toggle: withIndicator[5], saved: staleIndicatorOrder)
        check(indicatorGroups.visible == ["AudioVideoModule", "music", toggle, "sound", "Clock"],
              "重新出现的不可收纳状态项采用系统实际位置，不恢复过期的时钟右侧位置")
        var staleRuntimeGroups = groups
        staleRuntimeGroups.visible.append("AudioVideoModule")
        check(staleRuntimeGroups.includingNewItems(withIndicator.filter { $0.id != divider && $0.id != toggle },
                                                  divider: withIndicator[4], toggle: withIndicator[5], saved: staleIndicatorOrder) == indicatorGroups,
              "同身份状态项重现时也重新核对原生位置，不因已经识别而沿用失效顺序")
        do {
            try CollectionTransition.validate(groups: refreshedGroups, actual: expandedNative)
            check(true, "有效原生收纳区域允许直接切换，不受离线常驻项影响")
        } catch { check(false, "收纳区域回归：\(error)") }
        let renamed = expandedNative.map { item -> MenuItem in
            var result = item
            if item.id != divider && item.id != toggle {
                result = MenuItem(id: "new-" + item.id, pid: 999, bundleID: item.bundleID, appName: item.appName,
                                  title: item.title, frame: item.frame, axIdentifier: item.axIdentifier)
            }
            return result
        }
        let restarted = MenuGroups.initial(items: renamed.filter { $0.id != divider && $0.id != toggle }, divider: renamed[0], toggle: renamed[3], saved: saved)
        check(restarted.hidden == ["new-a", "new-b"], "应用 PID 和运行时图标 ID 变化后仍按稳定组件标识恢复分组")
        let rejoined = groups.includingNewItems(renamed.filter { $0.id != divider && $0.id != toggle }, divider: renamed[0], toggle: renamed[3], saved: saved)
        check(rejoined.hidden.filter { $0.hasPrefix("new-") } == ["new-a", "new-b"], "运行期间应用重启后重新加入原收纳组")
        check(groups.saved(items: native.filter { $0.id != "b" }, preserving: saved)["hidden"] == saved["hidden"], "其他成员离线时保存配置不丢失它的原分组和顺序")
        let absent = groups.order(collapsed: false, available: available.subtracting(["b"]))
        check(!absent.contains("b") && groups.hidden.contains("b"), "暂时离线的分组成员不影响现有排列且保留归属")

        // A fake native backend reproduces the reported displaced-neighbour result.
        var physical = ["a", "b", divider, "c", toggle]
        var moves = 0
        let expected = ["a", "b", "c", divider, toggle]
        do {
            let actual = try await ArrangementTransaction.apply(expected: expected, first: ArrangementStep(sourceID: "c", placement: .before(divider)), read: { items(physical) }, move: { source, _, placement in
                moves += 1
                if moves == 1 { physical = ["a", "c", divider, "b", toggle] }
                else { physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)! }
            })
            check(actual.map(\.id) == expected && moves > 1, "即使被拖图标已到位，也会修复被挤出隐藏区的邻居并验证全组")
        } catch { check(false, "邻居挤出回归应完成修复：\(error)") }
        physical = collapsed; moves = 0
        let legacy = ["music", "a", "b", divider, toggle, "sound", "Clock"]
        do {
            for order in [legacy, collapsed, legacy] {
                _ = try await ArrangementTransaction.apply(expected: order, read: { items(physical) }, move: { source, _, placement in
                    moves += 1; physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
                check(physical == order, "整组展开／收起往返后实际顺序与目标完全一致")
            }
        } catch { check(false, "分组往返应完成：\(error)") }
        let noOpMoves = moves
        do {
            _ = try await ArrangementTransaction.apply(expected: legacy, read: { items(physical) }, move: { _, _, _ in moves += 1 })
            check(moves == noOpMoves, "已经符合整组排列时不发送多余移动")
        } catch { check(false, "已完成排列不应失败") }

        // A visible, movable system indicator is a real neighbour even when it
        // cannot be hidden. Exercise the same preparation used by AppModel.
        do {
            var physical = [divider, toggle, "source", "AudioVideoModule", "last"]
            let current = items(physical)
            let group = MenuGroups(visible: Array(physical.dropFirst()), hidden: [])
            let proposed = group.moving("source", to: .before("last"), section: .visible)!
            let expected = [divider, toggle, "AudioVideoModule", "source", "last"]
            let plan = try ArrangementTransaction.singleEdit(groups: proposed, actual: current,
                sourceID: "source", placement: .before("last"))
            var moved: [String] = []
            _ = try await ArrangementTransaction.applySingle(expected: plan.expected, first: plan.first,
                actual: current.filter { !plan.ignored.contains($0.id) }, read: { items(physical) },
                move: { source, _, placement in
                    moved.append(source.id)
                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
            check(physical == expected && moved == ["source"],
                  "跨过不可收纳但可排序的系统组件，不能过滤中间邻居后误判无需移动")
        } catch { check(false, "跨过系统组件的主动排序：\(error)") }

        do {
            var cases = 0
            // The empty separator may be on either side of the system neighbour.
            for dividerIndex in 0...4 {
                for anchorIndex in 0...3 {
                    var visible = ["one", "AudioVideoModule", "two"]
                    visible.insert(toggle, at: anchorIndex)
                    let group = MenuGroups(visible: visible, hidden: [])
                    for sourceID in visible {
                        let remaining = visible.filter { $0 != sourceID }
                        for index in 0...remaining.count {
                            var physical = visible
                            physical.insert(divider, at: dividerIndex)
                            let initial = physical
                            var intended = remaining
                            intended.insert(sourceID, at: index)
                            let placement: Placement = index < remaining.count ? .before(remaining[index]) : .after(remaining.last!)
                            let proposed = group.moving(sourceID, to: placement, section: .visible)!
                            let plan = try ArrangementTransaction.singleEdit(groups: proposed, actual: items(physical), sourceID: sourceID, placement: placement)
                            var moved: [String] = []
                            _ = try await ArrangementTransaction.applySingle(expected: plan.expected, first: plan.first,
                                actual: items(physical).filter { !plan.ignored.contains($0.id) }, read: { items(physical) },
                                move: { source, _, placement in
                                    moved.append(source.id)
                                    physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                                })
                            guard physical.filter({ $0 != divider }) == intended,
                                  moved == (initial.filter({ $0 != divider }) == intended ? [] : [sourceID]) else {
                                throw ArrangementFailure.incomplete
                            }
                            cases += 1
                        }
                    }
                }
            }
            check(cases == 320, "320 种系统组件插入：空分隔项各位置、TuckBar 各位置及双向拖动遵守用户落点")
        } catch { check(false, "系统邻居与空边界组合：\(error)") }

        do {
            for boundary in [divider, MenuGroups.alwaysDividerID] {
                var physical = ["a", "AudioVideoModule", "b", boundary, toggle, "right"]
                if boundary != divider { physical.insert(divider, at: 5) }
                let group = MenuGroups(visible: ["AudioVideoModule", toggle, "right"],
                    hidden: boundary == divider ? ["a", "b"] : [], alwaysHidden: boundary == divider ? [] : ["a", "b"])
                let section: MenuSection = boundary == divider ? .hidden : .disabled
                let proposed = group.moving("a", to: .after("b"), section: section)!
                let plan = try ArrangementTransaction.singleEdit(groups: proposed, actual: items(physical), sourceID: "a", placement: .after("b"))
                var moved: [String] = []
                _ = try await ArrangementTransaction.applySingle(expected: plan.expected, first: plan.first,
                    actual: items(physical).filter { !plan.ignored.contains($0.id) }, read: { items(physical) },
                    move: { source, _, placement in
                        moved.append(source.id)
                        physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                    })
                check(plan.ignored.contains("AudioVideoModule") && physical.filter({ ["a", "b"].contains($0) }) == ["b", "a"] && moved == ["a"],
                      "\(section.title)内系统状态项维持例外位置，整理不顺带搬走它")
            }
        } catch { check(false, "收纳内系统例外回归：\(error)") }

        // Reproduce a move entirely to the right of TuckBar. Checking only the
        // source and its final next neighbour would incorrectly call this a no-op.
        do {
            var order = [divider, toggle, "first", "middle", "last"]
            var moved: [String] = []
            let expected = [divider, toggle, "middle", "first", "last"]
            let result = try await ArrangementTransaction.applySingle(expected: expected,
                first: ArrangementStep(sourceID: "first", placement: .before("last")),
                actual: items(order), read: { items(order) }, move: { source, _, placement in
                    moved.append(source.id)
                    order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                })
            check(order == expected && result.map(\.id) == expected && moved == ["first"],
                  "TuckBar 右侧向右插入必须跨过中间图标，不能被误判为无需移动")
        } catch { check(false, "TuckBar 右侧插入：\(error)") }

        do {
            var cases = 0
            for anchorIndex in 0...3 {
                var visible = ["one", "two", "three"]
                visible.insert(toggle, at: anchorIndex)
                let group = MenuGroups(visible: visible, hidden: [])
                for sourceID in visible {
                    let remaining = visible.filter { $0 != sourceID }
                    for index in 0...remaining.count {
                        var order = [divider] + visible
                        let initial = order
                        let destination: Placement = index < remaining.count ? .before(remaining[index]) : .after(remaining.last!)
                        let proposed = group.moving(sourceID, to: destination, section: .visible)!
                        let expected = proposed.nativeOrder(available: Set(order))
                        let sourceIndex = expected.firstIndex(of: sourceID)!
                        let first: Placement = sourceIndex + 1 < expected.count ? .before(expected[sourceIndex + 1]) : .after(expected[sourceIndex - 1])
                        var moved: [String] = []
                        let result = try await ArrangementTransaction.applySingle(expected: expected,
                            first: ArrangementStep(sourceID: sourceID, placement: first), actual: items(order),
                            read: { items(order) }, move: { source, _, placement in
                                moved.append(source.id)
                                order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                            })
                        guard result.map(\.id) == expected, moved == (initial == expected ? [] : [sourceID]) else {
                            throw ArrangementFailure.incomplete
                        }
                        cases += 1
                    }
                }
            }
            check(cases == 64, "64 种显示区插入覆盖 TuckBar 各位置、左右移动和重复落点，仅移动指定图标")
        } catch { check(false, "显示区插入完整性：\(error)") }

        // An inert separator is not a sorting prerequisite. Reproduce ordinary
        // edits while the empty always-hidden separator sits among hidden icons.
        let always = MenuGroups.alwaysDividerID
        let ordinary = MenuGroups(visible: ["v", toggle, "r"], hidden: ["h1", "h2", "h3"])
        for (sourceID, placement, section) in [
            ("h2", Placement.after("h3"), MenuSection.hidden),
            ("h2", Placement.before("v"), MenuSection.visible),
            ("v", Placement.after(toggle), MenuSection.visible)
        ] {
            var order = ["h1", "h2", always, "h3", divider, "v", toggle, "r"]
            let before = order
            let proposed = ordinary.moving(sourceID, to: placement, section: section)!
            let excluded = proposed.unusedBoundaryIDs
            var moved: [String] = []
            do {
                try CollectionTransition.validateNative(groups: ordinary, actual: items(order))
                let after = try await ArrangementTransaction.applySingle(
                    expected: proposed.nativeOrder(available: Set(order)).filter { !excluded.contains($0) },
                    first: ArrangementStep(sourceID: sourceID, placement: placement),
                    actual: items(order).filter { !excluded.contains($0.id) }, read: { items(order) },
                    move: { source, _, placement in
                        moved.append(source.id)
                        order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                    })
                try CollectionTransition.validateNative(groups: proposed, actual: after)
                check(moved == [sourceID] && before.filter { $0 != sourceID } == order.filter { $0 != sourceID },
                      "空完全隐藏边界无需搬动，主动整理只移动源图标：\(sourceID) → \(section.title)")
            } catch { check(false, "空边界下主动整理：\(error)") }
        }
        do {
            var order = ["v", always, divider, toggle, "r"]
            let allVisible = MenuGroups(visible: ["v", toggle, "r"], hidden: [])
            let proposed = allVisible.moving("v", to: .after("r"), section: .visible)!
            let excluded = proposed.unusedBoundaryIDs
            var moved: [String] = []
            for _ in 0..<2 {
                let result = try await ArrangementTransaction.applySingle(
                    expected: proposed.nativeOrder(available: Set(order)).filter { !excluded.contains($0) },
                    first: ArrangementStep(sourceID: "v", placement: .after("r")),
                    actual: items(order).filter { !excluded.contains($0.id) }, read: { items(order) },
                    move: { source, _, placement in
                        moved.append(source.id)
                        order = ArrangementTransaction.inserting(source.id, at: placement, into: order)!
                    })
                try CollectionTransition.validateNative(groups: proposed, actual: result)
                check(Set(result.map(\.id)) == Set(order), "两组为空时排序及重复落点均保留完整回读")
            }
            check(moved == ["v"], "两条空边界均不搬动，重复落点不发送手势")
            let activated = allVisible.moving("v", to: .before(always), section: .disabled)!
            check(allVisible.unusedBoundaryIDs.subtracting(activated.unusedBoundaryIDs) == [always],
                  "主动拖入空组时仍识别需要就位的边界，不能当作无关项忽略")
        } catch { check(false, "空组排序与激活：\(error)") }

        // The editor path moves only the explicitly dropped item.
        // Repair remains independently tested above and is not called by a drop.
        physical = ["a", "b", divider, "music", toggle, "sound", "Clock"]; moves = 0
        let singleExpected = ["a", "b", "music", divider, toggle, "sound", "Clock"]
        let first = ArrangementStep(sourceID: "music", placement: .before(divider))
        do {
            let result = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: items(physical), read: { items(physical) }, move: { source, _, placement in
                    check(source.id == "music", "拖放只拾取松手的源图标，不搬邻居或边界")
                    moves += 1; physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
                })
            check(result.map(\.id) == singleExpected && moves == 1, "跨区单项拖放当场落实并完整核对受影响区域")
            _ = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: result, read: { items(physical) }, move: { _, _, _ in moves += 1 })
            check(moves == 1, "重复同一落点不发送多余手势")
        } catch { check(false, "单项拖放应成功：\(error)") }
        // 2026-11-02: unrelated region changes are diagnostic, not a veto
        // on a completed local drop. These replace global-layout rejection.
        physical = ["a", "b", divider, "music", toggle, "sound", "Clock"]; moves = 0
        do {
            let after = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: items(physical), read: { items(physical) }, move: { source, _, placement in
                    moves += 1
                    physical = ["a", "music", divider, "b", toggle, "sound", "Clock"]
                    check(source.id == "music" && placement.targetID == divider, "局部整理只发送本次源和目标的手势")
                })
            check(moves == 1 && LayoutRules.verified(sourceID: "music", placement: .before(divider), items: after),
                  "本次落点已到位时，无关邻居变化不否定操作、不触发修复")
            _ = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: items(physical), read: { items(physical) }, move: { _, _, _ in moves += 1 })
            check(moves == 1, "已有其他分区差异时仍可继续整理，重复本次落点无需手势")
        } catch { check(false, "布局差异不阻断单项整理：\(error)") }
        do {
            physical = ["a", "b", divider, "music", toggle, "sound", "Clock"]
            _ = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: items(physical), read: { items(physical) }, move: { _, _, _ in moves += 1 })
            check(false, "没有到达本次落点不能报告移动成功")
        } catch ArrangementFailure.incomplete { check(true, "保留本次落点结果核对，失败不改写分组") }
        catch { check(false, "局部未移动错误：\(error)") }
        do {
            let before = items(["a", "b", divider, "music", toggle, "sound", "Clock"])
            let source = before.first { $0.id == "music" }!, target = before.first { $0.id == divider }!
            var reads = 0
            let final = items(singleExpected)
            let acknowledged = try await NativeLayoutAcknowledgement.wait(source: source, target: target, placement: .before(divider), read: {
                reads += 1; return reads == 1 ? before : final
            })
            check(reads == 2 && acknowledged.map(\.id) == singleExpected, "移动回读忽略旧快照，收到真实落点后立即完成")
            reads = 0
            _ = try await NativeLayoutAcknowledgement.wait(source: source, target: target, placement: .before(divider), read: { reads += 1; return final })
            check(reads == 1, "落点已完成时不强制等待 400 毫秒或全菜单栏稳定")
            do {
                _ = try await NativeLayoutAcknowledgement.wait(source: source, target: target, placement: .before(divider), timeout: .milliseconds(15), read: { before })
                check(false, "系统未移动不能确认成功")
            } catch { check(true, "原生落点无响应时有界超时") }
            do {
                _ = try await NativeLayoutAcknowledgement.wait(source: source, target: target, placement: .before(divider), read: { final.filter { $0.id != "music" } })
                check(false, "源窗口消失不能确认成功")
            } catch { check(true, "原生回读源图标消失立即停止") }
        } catch { check(false, "原生落点回读应成功：\(error)") }
        physical = collapsed; moves = 0
        do {
            _ = try await ArrangementTransaction.apply(expected: legacy, read: { items(physical) }, move: { _, _, _ in moves += 1 })
            check(false, "无效移动不能报告成功")
        } catch {
            check(moves == 2 && physical == collapsed, "系统连续两次不响应时有界停止，保留真实结果")
        }
        do {
            _ = try await ArrangementTransaction.apply(expected: legacy, read: { items(collapsed + ["new-status"]) }, move: { _, _, _ in check(false, "组件变化后不得继续移动") })
            check(false, "新组件出现不能直接收起")
        } catch { check(true, "整理过程中新增组件会停止收起，防止未分类状态图标被隐藏") }
        do {
            _ = try await ArrangementTransaction.apply(expected: legacy, read: { items(collapsed.filter { $0 != "a" }) }, move: { _, _, _ in check(false, "成员消失后不得继续移动") })
            check(false, "成员消失不能报告完成")
        } catch { check(true, "分组成员消失时停止并要求重新读取") }
        do {
            physical = ["a", "BentoBox-0", "b", "Clock"]
            _ = try await ArrangementTransaction.apply(expected: ["a", "b", "BentoBox-0", "Clock"], read: { items(physical) }, move: { source, _, placement in
                check(source.canMove, "修复不移动系统固定组件")
                physical = ArrangementTransaction.inserting(source.id, at: placement, into: physical)!
            })
            check(physical == ["a", "b", "BentoBox-0", "Clock"], "固定组件之间被插入其他图标时只移动可移动成员")
        } catch { check(false, "固定组件邻居修复应完成：\(error)") }
        moves = 0
        do {
            _ = try await ArrangementTransaction.apply(expected: legacy, read: { items(collapsed) }, move: { _, _, _ in
                moves += 1; throw CancellationError()
            })
            check(false, "取消不能报告完成")
        } catch { check(moves == 1, "用户中断后立即停止，不继续移动其他组员") }
        for count in [0, 1, 25] {
            let collected = (0..<count).map { "collected-\($0)" }
            let folder = MenuGroups(visible: ["left-app", toggle, "right-app"], hidden: collected)
            let ids = Set(folder.visible + folder.hidden + [divider])
            check(folder.order(collapsed: false, available: ids) == ["left-app", divider] + collected + [toggle, "right-app"] &&
                  folder.order(collapsed: true, available: ids) == (collected.isEmpty ? ["left-app", divider, toggle, "right-app"] : collected + [divider, "left-app", toggle, "right-app"]),
                  "R03：0／1／25 项收纳均按 L D H T R 展开，空收纳不改变物理顺序")
            do {
                try CollectionTransition.validate(groups: folder, actual: items(folder.order(collapsed: false, available: ids)))
                check(true, "保留自由锚点的收纳区域可直接切换")
            } catch { check(false, "收纳区域验证失败：\(error)") }
        }
        var known = items(["one", "two"])
        let windows = known.enumerated().map { index, item in
            ItemWindow(id: UInt32(index + 1), ownerPID: 1, ownerBundleID: "fixture", title: item.id, frame: item.frame, layer: 25)
        }
        for index in known.indices { known[index].window = windows[index] }
        let shifted = windows.map { ItemWindow(id: $0.id, ownerPID: $0.ownerPID, ownerBundleID: $0.ownerBundleID, title: $0.title, frame: $0.frame.offsetBy(dx: -4000, dy: 0), layer: $0.layer) }
        check(CollectionSnapshot.resolve(items: known, windows: shifted)?.first?.frame == shifted.first?.frame, "通过同窗口身份读取收起后负坐标，不遍历应用辅助功能树")
        check(CollectionSnapshot.resolve(items: known, windows: Array(windows.dropFirst()))?.map(\.id) == Array(known.dropFirst()).map(\.id), "窗口消失时保留其余在线身份，分组中的离线成员独立保留")
        check(CollectionSnapshot.resolve(items: known, windows: windows + [windows[0]]) == nil, "窗口新增或重复时放弃快速读取")
        let replaced = [ItemWindow(id: 1, ownerPID: 99, ownerBundleID: "fixture", title: "one", frame: windows[0].frame, layer: 25), windows[1]]
        check(CollectionSnapshot.resolve(items: known, windows: replaced) == nil, "窗口 ID 被另一进程复用时不得沿用身份")
        let otherRow = windows.map { ItemWindow(id: $0.id, ownerPID: $0.ownerPID, ownerBundleID: $0.ownerBundleID, title: $0.title, frame: $0.frame.offsetBy(dx: 0, dy: -1000), layer: $0.layer) }
        check(CollectionSnapshot.resolve(items: known, windows: otherRow) == nil, "菜单栏换屏时重新发现，不用旧坐标切换")
        return passed
    }
}
