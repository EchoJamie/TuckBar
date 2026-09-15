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
        check(unmanaged.hidden.isEmpty && unmanaged.visible == ["a", "b", toggle, "music", "sound", "Clock"],
              "启动新图标只纳入记录，不因位于 D 左侧自动归入收纳")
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

        // The Ice-style editor path moves only the explicitly dropped item.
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
        physical = ["a", "b", divider, "music", toggle, "sound", "Clock"]; moves = 0
        do {
            _ = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: items(physical), read: { items(physical) }, move: { _, _, _ in
                    moves += 1; physical = ["a", "music", divider, "b", toggle, "sound", "Clock"]
                })
            check(false, "邻居被挤出分区不能虚报拖放成功")
        } catch { check(moves == 1, "单项拖放发现邻居错位时停止，不能悄悄进入循环修复") }
        do {
            _ = try await ArrangementTransaction.applySingle(expected: singleExpected, first: first,
                actual: items(physical), read: { items(physical) }, move: { _, _, _ in moves += 1 })
            check(false, "旧布局不兼容时不能继续单项拖放")
        } catch { check(moves == 1, "旧布局需要恢复时，拖放准备阶段即停止且不改分组") }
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
