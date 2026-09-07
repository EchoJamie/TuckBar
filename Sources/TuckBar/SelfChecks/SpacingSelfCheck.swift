import Foundation

/// No real CFPreferences backend is constructed by these checks.
enum SpacingSelfCheck {
    private final class MemoryStore: SpacingStore {
        var value: SpacingSnapshot
        var writes: [SpacingPair] = []
        var failures: Set<Int> = []
        var ignored: Set<Int> = []
        init(_ value: SpacingSnapshot) { self.value = value }
        func read() throws -> SpacingSnapshot { value }
        func writeHost(_ pair: SpacingPair) throws {
            writes.append(pair)
            if ignored.contains(writes.count) { return }
            if failures.contains(writes.count) {
                value = SpacingSnapshot(host: SpacingPair(spacing: pair.spacing, padding: value.host.padding), global: value.global)
                throw SpacingFailure.writeFailed
            }
            value = SpacingSnapshot(host: pair, global: value.global)
        }
    }

    @MainActor static func run() -> Int {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            count += 1
            print("PASS: \(title)")
        }
        do {
            let compact = try SpacingChoice.compact.values(customGap: 12)
            // Preset/range expectations changed with the user's smaller-range request.
            check(compact == SpacingPair(spacing: 2, padding: 1), "紧凑间距和点击留白配套生成")
            check((try? SpacingChoice.custom.values(customGap: -1)) == nil, "拒绝负间距")
            check((try? SpacingChoice.custom.values(customGap: 13)) == nil, "拒绝超出新上限的间距")
            check((try? SpacingChoice.custom.values(customGap: 0)) == SpacingPair(spacing: 0, padding: 0), "自定义零值同步去掉间距及附加留白下限")
            check((try? SpacingChoice.custom.values(customGap: 12)) == SpacingPair(spacing: 12, padding: 6), "自定义上限为 12")
            let inherited = SpacingPair(spacing: 18, padding: 9)
            let before = SpacingSnapshot(host: SpacingPair(spacing: 11, padding: nil), global: inherited)
            let draftStore = MemoryStore(before)
            let draft = SpacingModel(store: draftStore, defaults: UserDefaults(suiteName: "TuckBar.SpacingCheck." + UUID().uuidString)!)
            draft.reload()
            check(!draft.hasDraft && draft.target == before.host && draftStore.writes.isEmpty,
                  "读取独立留白的自定义设置不产生待应用改动")
            draft.selectCustomGap(4)
            check(draft.hasDraft && draft.target == SpacingPair(spacing: 4, padding: 2) && draftStore.writes.isEmpty,
                  "实际调整滑块后才产生配套间距草稿，尚不写入")
            draft.reload()
            check(!draft.hasDraft && draft.target == before.host && draftStore.writes.isEmpty,
                  "重新读取撤销间距草稿并保留现有留白")
            let store = MemoryStore(before)
            let saved = try SpacingTransaction.apply(compact, expected: before, store: store)
            check(saved.host == compact && store.writes.count == 1, "保存两项间距后回读核对")
            check(saved.global == inherited, "不写入其他主机共享的全局设置")
            let unchanged = try SpacingTransaction.apply(compact, expected: saved, store: store)
            check(unchanged == saved && store.writes.count == 1, "相同值不重复写入")
            let reset = try SpacingTransaction.apply(.inherited, expected: saved, store: store)
            check(reset.host == .inherited && reset.global == inherited, "系统设置只删除本机覆盖并保留继承值")
            let restored = try SpacingTransaction.apply(before.host, expected: reset, store: store)
            check(restored == before, "恢复原值同时保留原先不存在的键")
            let backup = try JSONEncoder().encode(before.host)
            let decoded = try JSONDecoder().decode(SpacingPair.self, from: backup)
            check(decoded == before.host, "恢复记录保留数值及缺省状态")

            let suite = "TuckBar.SpacingCheck." + UUID().uuidString
            let preferences = UserDefaults(suiteName: suite)!
            defer { preferences.removePersistentDomain(forName: suite) }
            let modelStore = MemoryStore(before)
            var model = SpacingModel(store: modelStore, defaults: preferences)
            model.reload()
            check(model.save(before.host) && model.original == nil, "同值刷新不建立本轮起点")
            for (preset, gap) in [(SpacingChoice.compact, 2), (.balanced, 6), (.spacious, 10)] {
                model.selectChoice(preset)
                check(model.customGap == Double(gap) && model.target == SpacingPair(spacing: gap, padding: gap / 2),
                      "选择 \(preset.title) 立即同步滑块数值")
                check(model.save(model.target!) && model.customGap == Double(gap), "保存 \(preset.title) 后滑块仍显示对应值")
                model.selectChoice(.custom)
                check(model.customGap == Double(gap) && !model.hasDraft, "预设转自定义不会跳回旧滑块值")
            }
            let capturedAt = model.originalCapturedAt
            check(model.original == before.host && capturedAt != nil && model.recoveryDescription.contains(before.host.summary),
                  "本轮多次应用仍显示相同起点和记录时间")
            // Continuation metadata only: never launch or restart an application.
            let continuation = UUID().uuidString
            try model.prepareAdjustmentBatchContinuation(token: continuation)
            model = SpacingModel(store: modelStore, defaults: preferences, resumeToken: continuation)
            model.reload()
            check(model.original == before.host && model.originalCapturedAt == capturedAt,
                  "匹配的间距续接标记保留本轮起点和时间")
            model.selectCustomGap(3)
            check(model.choice == .custom && model.target == SpacingPair(spacing: 3, padding: 1), "拖动预设滑块后进入自定义并保留整数映射")
            model.selectChoice(.system)
            check(model.target == .inherited && model.save(.inherited) && model.choice == .system, "系统设置不伪造固定间距")
            check(model.save(model.original!) && modelStore.value.host == before.host && model.originalCapturedAt == capturedAt,
                  "恢复本轮起点包括独立留白且不覆盖本轮备份")
            // User changed the recovery scope from lifetime-wide to one batch.
            model.endAdjustmentBatch()
            check(model.original == nil && !model.canRestore && modelStore.value.host == before.host,
                  "离开页面或关闭窗口结束本轮，不撤回当前间距")
            let baseline = SpacingPair(spacing: 4, padding: 2)
            modelStore.value = SpacingSnapshot(host: baseline, global: inherited)
            model.reload()
            check(model.save(compact) && model.original == baseline, "下一轮以当时保存的间距为起点")
            check(model.save(SpacingPair(spacing: 6, padding: 3)) && model.original == baseline,
                  "本轮多次试值不改写起点")
            let secondTime = model.originalCapturedAt
            model.reload()
            check(model.save(modelStore.value.host) && model.originalCapturedAt == secondTime && model.original == baseline,
                  "重新读取和同值刷新都不结束或覆盖本轮")
            check(model.save(model.original!) && !model.canRestore && model.original == baseline,
                  "恢复到本轮起点后禁用重复恢复，但继续保留本轮")
            check(model.save(compact) && model.original == baseline && model.canRestore,
                  "恢复后继续试值仍可回到同一个本轮起点")
            model = SpacingModel(store: modelStore, defaults: preferences)
            model.reload()
            check(model.original == nil && !model.canRestore, "普通重新打开不延续上一轮")
            check(model.save(baseline), "准备验证续接标记的消费")
            try model.prepareAdjustmentBatchContinuation(token: continuation)
            model = SpacingModel(store: modelStore, defaults: preferences, resumeToken: continuation)
            check(model.original != nil, "续接标记首次使用可恢复批次")
            model = SpacingModel(store: modelStore, defaults: preferences, resumeToken: continuation)
            check(model.original == nil, "消费过的续接标记不能重新激活旧批次")
            preferences.set(try JSONEncoder().encode(before.host), forKey: "spacing.originalHostValues.v1")
            let legacy = SpacingModel(store: modelStore, defaults: preferences)
            check(legacy.original == nil && legacy.recoveryDescription.contains("本轮"),
                  "旧永久首次备份不冒充当前这轮起点")
            check(SpacingAdjustmentBatch.resumeToken(arguments: ["app", "--spacing-resume", continuation]) == continuation &&
                  SpacingAdjustmentBatch.resumeToken(arguments: ["app", "--spacing-resume"]) == nil &&
                  SpacingAdjustmentBatch.resumeToken(arguments: ["app", "--spacing-resume", "invalid"]) == nil,
                  "只有有效续接参数允许批次恢复")
            modelStore.value = SpacingSnapshot(host: SpacingPair(spacing: 20, padding: 10), global: inherited)
            model.reload()
            check(model.customGap == 20 && model.customValueOutsideRange && !model.hasDraft && model.target == modelStore.value.host,
                  "旧范围数值读取不裁剪或静默修改，明确显示范围外状态")
            model.selectChoice(.system)
            check(model.target == .inherited, "旧值超范围也可选择系统设置，不受自定义范围拦截")
            model.selectCustomGap(12)
            check(!model.customValueOutsideRange && model.hasDraft && model.target == SpacingPair(spacing: 12, padding: 6),
                  "旧值仅在用户明确调整后进入新范围")

            let drift = MemoryStore(SpacingSnapshot(host: compact, global: inherited))
            do {
                _ = try SpacingTransaction.apply(.inherited, expected: before, store: drift)
                check(false, "必须拒绝覆盖外部修改")
            } catch SpacingFailure.changedExternally {
                check(drift.writes.isEmpty, "外部修改后拒绝写入并要求重新读取")
            }
            let partial = MemoryStore(before)
            partial.failures = [1]
            do {
                _ = try SpacingTransaction.apply(compact, expected: before, store: partial)
                check(false, "部分写入失败不得成功")
            } catch SpacingFailure.writeFailed {
                check(partial.value == before && partial.writes.count == 2, "部分写入失败回滚到操作前快照")
            }
            let ignored = MemoryStore(before)
            ignored.ignored = [1]
            do {
                _ = try SpacingTransaction.apply(compact, expected: before, store: ignored)
                check(false, "系统忽略写入不得成功")
            } catch SpacingFailure.writeFailed {
                check(ignored.value == before, "回读不匹配时报告失败并恢复")
            }
            let batchFailure = MemoryStore(before)
            batchFailure.failures = [1]
            let failedBatch = SpacingModel(store: batchFailure, defaults: preferences)
            failedBatch.reload()
            check(!failedBatch.save(compact) && failedBatch.original == nil && batchFailure.value == before,
                  "本轮首次写入失败且回滚成功时不保留虚假的已调整批次")
            let rollbackFailure = MemoryStore(before)
            rollbackFailure.failures = [1, 2]
            rollbackFailure.ignored = [2]
            let recoverableBatch = SpacingModel(store: rollbackFailure, defaults: preferences)
            recoverableBatch.reload()
            check(!recoverableBatch.save(compact) && recoverableBatch.original == before.host,
                  "首次写入失败且回滚不完整时仍保留本轮起点供恢复")
            let rollback = MemoryStore(before)
            rollback.failures = [1, 2]
            do {
                _ = try SpacingTransaction.apply(compact, expected: before, store: rollback)
                check(false, "回滚失败必须明确上报")
            } catch SpacingFailure.rollbackFailed {
                check(true, "区分保存失败和恢复失败")
            }
        } catch {
            fputs("FAIL: Unexpected spacing check error: \(error)\n", stderr)
            exit(1)
        }
        return count
    }
}
