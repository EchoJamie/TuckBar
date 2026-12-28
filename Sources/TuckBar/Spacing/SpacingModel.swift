import AppKit
import Combine

struct SpacingAdjustmentBatch: Codable {
    let original: SpacingPair
    let startedAt: Date
    var resumeToken: String?

    static func resumeToken(arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "--spacing-resume"), index + 1 < arguments.count,
              UUID(uuidString: arguments[index + 1]) != nil else { return nil }
        return arguments[index + 1]
    }
}

@MainActor
final class SpacingModel: ObservableObject {
    @Published var choice: SpacingChoice = .system
    @Published var customGap = 6.0
    @Published private(set) var snapshot: SpacingSnapshot?
    @Published private var adjustmentBatch: SpacingAdjustmentBatch?
    var original: SpacingPair? { adjustmentBatch?.original }
    var originalCapturedAt: Date? { adjustmentBatch?.startedAt }
    @Published private(set) var message: String?
    @Published private(set) var isError = false
    @Published private(set) var receipt: SpacingRefreshReceipt?
    @Published private(set) var refreshing = false
    @Published private(set) var progress: String?
    private let receiptKey = "spacing.refreshReceipt.v1"
    private let store: SpacingStore
    private let defaults: UserDefaults
    private let batchKey = "spacing.adjustmentBatch.v1"
    private var hasLoaded = false
    private var loadedChoice: SpacingChoice?
    private var loadedCustomGap: Double?

    init(store: SpacingStore = SystemSpacingStore(), defaults: UserDefaults = .standard, resumeToken: String? = nil) {
        self.store = store
        self.defaults = defaults
        // Only the matching spacing relaunch continues a batch. A normal launch,
        // stale token, or old lifetime-wide backup must not supply a new baseline.
        if let resumeToken, let data = defaults.data(forKey: batchKey),
           let batch = try? JSONDecoder().decode(SpacingAdjustmentBatch.self, from: data), batch.resumeToken == resumeToken {
            adjustmentBatch = batch
            adjustmentBatch?.resumeToken = nil
            do { try persistAdjustmentBatch() }
            catch { endAdjustmentBatch() }
        } else {
            defaults.removeObject(forKey: batchKey)
        }
    }

    var target: SpacingPair? {
        // Existing custom values can have independently chosen padding. Merely
        // reading them must not manufacture a pending edit or normalize them.
        if choice == loadedChoice && (choice != .custom || customGap == loadedCustomGap) {
            return snapshot?.host
        }
        if choice == .system { return .inherited }
        guard customGap.isFinite, (0.0...12.0).contains(customGap) else { return nil }
        return try? choice.values(customGap: Int(customGap))
    }
    // A previously saved value may still need application reloads to take effect.
    var canApply: Bool { !refreshing && snapshot != nil && target != nil }
    var canRestore: Bool { !refreshing && original != nil && snapshot != nil && original != snapshot?.host }
    var canRetry: Bool { !refreshing && receipt?.pending.isEmpty == false && receipt?.value == snapshot?.host }
    var hasDraft: Bool { target != nil && target != snapshot?.host }
    var currentTitle: String {
        guard let host = snapshot?.host else { return L10n.t("尚未读取") }
        if host == .inherited { return L10n.t("沿用系统设置") }
        for option in [SpacingChoice.compact, .balanced, .spacious] {
            if host == (try? option.values(customGap: 6)) { return "\(option.title) · \(host.summary)" }
        }
        return L10n.t("自定义 · %@", host.summary)
    }

    var recoveryDescription: String {
        guard let original else { return L10n.t("本轮首次应用新间距时记录起点；离开此页或关闭设置窗口即结束本轮。") }
        let time = originalCapturedAt.map {
            $0.formatted(.dateTime.year().month().day().hour().minute().locale(Locale.current))
        } ?? ""
        return L10n.t("本轮起点：%@ · %@。本轮内多次应用不覆盖；离开此页或关闭设置窗口即结束本轮。", original.summary, time)
    }

    var recoveryTitle: String { L10n.t("恢复本轮调整前") + (original.map { " · \($0.summary)" } ?? "") }

    func endAdjustmentBatch() {
        adjustmentBatch = nil
        defaults.removeObject(forKey: batchKey)
    }

    /// Persist only continuation metadata; no application lifecycle operation.
    func prepareAdjustmentBatchContinuation(token: String) throws {
        guard adjustmentBatch != nil else { return }
        adjustmentBatch?.resumeToken = token
        try persistAdjustmentBatch()
    }

    private func persistAdjustmentBatch() throws {
        guard let adjustmentBatch else { return }
        let data = try JSONEncoder().encode(adjustmentBatch)
        defaults.set(data, forKey: batchKey)
        guard defaults.synchronize(), defaults.data(forKey: batchKey) == data else { throw SpacingFailure.backupUnavailable }
    }

    var customValueOutsideRange: Bool { !(0.0...12.0).contains(customGap) }

    func selectChoice(_ value: SpacingChoice) {
        choice = value
        if let gap = value.presetGap { customGap = Double(gap) }
    }

    func selectCustomGap(_ gap: Double) {
        guard gap.isFinite, (0.0...12.0).contains(gap) else { return }
        customGap = gap
        choice = .custom
    }

    func loadIfNeeded() { if !hasLoaded { reload() } }

    func reload() {
        do {
            let current = try store.read()
            adopt(current)
            hasLoaded = true
            // Do not claim that a stored preference has already changed the live menu bar.
            message = nil
            isError = false
        } catch {
            snapshot = nil
            message = error.localizedDescription
            isError = true
        }
    }

    private func adopt(_ current: SpacingSnapshot) {
        snapshot = current
        // Both preset and custom reads update the same numeric control. Keep
        // legacy values intact; loading settings never clamps a saved value.
        customGap = Double(current.host.spacing ?? current.global.spacing ?? 6)
        if current.host == .inherited {
            choice = .system
        } else if let matching = [SpacingChoice.compact, .balanced, .spacious].first(where: {
            (try? $0.values(customGap: 6)) == current.host
        }) {
            choice = matching
        } else {
            choice = .custom
        }
        loadedChoice = choice
        loadedCustomGap = customGap
    }

    @discardableResult func save(_ target: SpacingPair) -> Bool {
        guard let expected = snapshot else { return false }
        var startedBatch = false
        do {
            // Detect external changes before capturing an initial recovery point.
            guard try store.read() == expected else { throw SpacingFailure.changedExternally }
            if original == nil && expected.host != target {
                adjustmentBatch = SpacingAdjustmentBatch(original: expected.host, startedAt: Date())
                startedBatch = true
                try persistAdjustmentBatch()
            }
            let saved = try SpacingTransaction.apply(target, expected: expected, store: store)
            adopt(saved)
            receipt = nil
            defaults.removeObject(forKey: receiptKey)
            message = L10n.t("设置已保存，正在准备刷新菜单栏应用。")
            isError = false
            return true
        } catch {
            // A failed first write with confirmed rollback did not start an
            // adjustment. Keep the baseline if rollback itself was incomplete.
            if startedBatch, (try? store.read())?.host == expected.host { endAdjustmentBatch() }
            // Require an explicit reload after a failure; never silently overwrite a new value.
            snapshot = nil
            message = error.localizedDescription
            isError = true
            return false
        }
    }

    func resumeRefreshReport() {
        guard let data = defaults.data(forKey: receiptKey),
              var restored = try? JSONDecoder().decode(SpacingRefreshReceipt.self, from: data) else { return }
        if let own = restored.targets.first(where: \.isSelf), own.pid != getpid(),
           (NSRunningApplication(processIdentifier: own.pid)?.bundleIdentifier != own.bundleID ||
            NSRunningApplication(processIdentifier: own.pid)?.launchDate != own.launchedAt) {
            restored.completed.insert(own.id)
            restored.problems.removeValue(forKey: own.id)
        }
        receipt = restored
        loadIfNeeded()
        finishRefresh()
    }

    func beginRefresh(_ value: SpacingPair, targets: [SpacingRefreshTarget], retry: Bool) throws {
        if !retry { receipt = SpacingRefreshReceipt(id: UUID().uuidString, value: value, targets: targets) }
        guard receipt?.value == value, try store.read() == snapshot else { throw SpacingFailure.changedExternally }
        try persistReceipt()
        refreshing = true
        progress = L10n.t("准备重新打开相关应用…")
    }

    func refreshApplications() async throws {
        guard let receipt else { return }
        for target in receipt.pending where !target.isSelf {
            if Task.isCancelled { break }
            guard try store.read() == snapshot else { throw SpacingFailure.changedExternally }
            progress = target.isControlCenter ? L10n.t("正在重新加载 Control Center…") : L10n.t("正在重新打开 %@…", target.name)
            do {
                try await SpacingReloader.reopen(target)
                self.receipt?.completed.insert(target.id)
                self.receipt?.problems.removeValue(forKey: target.id)
            } catch { self.receipt?.problems[target.id] = error.localizedDescription }
            try persistReceipt()
        }
    }

    func prepareSelfRelaunch() throws -> Bool {
        guard !Task.isCancelled, let receipt, receipt.pending.contains(where: \.isSelf) else { return false }
        try persistReceipt()
        progress = L10n.t("正在重新打开 TuckBar…")
        try prepareAdjustmentBatchContinuation(token: receipt.id)
        try SpacingSelfRelaunch.prepare(token: receipt.id)
        return true
    }

    func finishRefresh() {
        refreshing = false; progress = nil
        let pending = receipt?.pending ?? []
        if let receipt, let snapshot, receipt.value != snapshot.host {
            message = L10n.t("间距设置已在其他位置变化。请重新选择要应用的设置。")
            isError = true
            return
        }
        isError = !pending.isEmpty
        message = pending.isEmpty ? L10n.t("菜单栏应用已刷新，请查看当前菜单栏的实际间距。") :
            L10n.t("设置已保存，%@ 尚待刷新。", pending.map(\.name).joined(separator: L10n.t("、")))
        try? persistReceipt()
    }

    func fail(_ text: String, stop: Bool = true) {
        message = text; isError = true
        if stop { refreshing = false; progress = nil }
    }

    private func persistReceipt() throws {
        guard let receipt else { return }
        let data = try JSONEncoder().encode(receipt)
        defaults.set(data, forKey: receiptKey)
        guard defaults.synchronize(), defaults.data(forKey: receiptKey) == data else {
            throw SpacingReloadFailure(reason: L10n.t("无法保存应用刷新进度。"))
        }
    }
}
