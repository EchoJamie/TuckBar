import AppKit
import ApplicationServices
import SwiftUI
import os

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var collapsed = false
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var screenCaptureTrusted = CGPreflightScreenCaptureAccess()
    @Published private(set) var preview: MenuBarPreview?
    @Published private(set) var previewError: String?
    @Published private(set) var conflictingApps: [String] = []
    @Published private(set) var items: [MenuItem] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var isMoving = false
    @Published private(set) var spacingUnresolved: [String] = []
    @Published var settingsPage: SettingsPage = SettingsPage(rawValue: UserDefaults.standard.string(forKey: "settingsPage") ?? "") ?? .arrangement {
        didSet {
            guard oldValue != settingsPage else { return }
            if oldValue == .spacing { spacing.endAdjustmentBatch() }
            if settingsPage == .spacing { spacing.reload() }
            UserDefaults.standard.set(settingsPage.rawValue, forKey: "settingsPage")
            editorDrag = nil; draggedID = nil
            if !settingsPage.needsPreview { pausePreview() }
            else { Task { await refresh() } }
        }
    }
    var restartingSelf = false
    @Published private(set) var message: String?
    @Published private(set) var messageIsError = false
    @Published private(set) var dividerX: CGFloat?
    @Published private(set) var groups: MenuGroups?
    @Published private(set) var layoutPending = false
    @Published var draggedID: String?
    @Published var editorDrag: EditorDrag?
    @Published var triggerPreferences = CollectionTriggerPreferences(values: UserDefaults.standard.dictionaryRepresentation()) {
        didSet {
            for (key, value) in triggerPreferences.storedValues { UserDefaults.standard.set(value, forKey: key) }
            bar.configureTriggers(triggerPreferences)
        }
    }
    @Published var autoHide: Bool = UserDefaults.standard.bool(forKey: "autoHide") {
        didSet { UserDefaults.standard.set(autoHide, forKey: "autoHide") }
    }
    let bar = StatusBarController()
    let spacing = SpacingModel(resumeToken: SpacingAdjustmentBatch.resumeToken(arguments: CommandLine.arguments))
    let loginItem = LoginItemModel()
    private let reader = AccessibilityReader()
    private var timer: Timer?
    private var editing = false
    private var restoreCollapsed = false
    private var desiredCollapsed = false
    private var alwaysCollapsed = false
    private var lastExpanded = Date()
    private var generation = 0
    private var moveTask: Task<Void, Never>?
    private var toggleTarget: Bool?
    private var collapseCompletion: (() -> Void)?
    private var editorToggle: MenuItem?
    private var collectionRecovery = CollectionRecovery()
    private var iconCache: [String: (windowID: CGWindowID?, image: NSImage)] = [:]
    private let toggleLog = Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle")
    private var wantsManagement = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true

    private var setupFlow: SetupFlow {
        SetupFlow(trusted: trusted, screenCaptureTrusted: screenCaptureTrusted, hasConflicts: !conflictingApps.isEmpty, wantsManagement: wantsManagement)
    }
    var stage: SetupFlow.Stage { setupFlow.stage }

    private var editorItems: [MenuItem] { items + [preview?.controls.first(where: { $0.id == MenuGroups.toggleID }) ?? editorToggle].compactMap { $0 } }
    var hiddenItems: [MenuItem] {
        guard let groups else { return items.filter { $0.frame.midX < (dividerX ?? -.infinity) } }
        return groups.hidden.compactMap { id in editorItems.first(where: { $0.id == id }) }
    }
    var visibleItems: [MenuItem] {
        guard let groups else { return editorItems.filter { $0.frame.midX >= (dividerX ?? -.infinity) } }
        return groups.visible.compactMap { id in editorItems.first(where: { $0.id == id }) }
    }
    var editorRowHeight: CGFloat { min(64, max(24, editorItems.map { $0.frame.height }.max() ?? 24)) }

    // Native context-menu tracking can briefly hand focus back before its action.
    // Explicit editor commands still verify window identities before moving.
    var canArrange: Bool { editing && enabled && trusted && screenCaptureTrusted && preview != nil && !isMoving && conflictingApps.isEmpty && !collapsed }

    func start() {
        toggleLog.notice("app build=\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown", privacy: .public)")
        spacing.resumeRefreshReport()
        bar.onToggle = { [weak self] in self?.toggle() }
        bar.onSetCollapsed = { [weak self] value in self?.setCollapsed(value) }
        bar.configureTriggers(triggerPreferences)
        bar.onDisable = { [weak self] in
            self?.disable()
            self?.bar.onOpen?()
        }
        updateEnvironment()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.updateEnvironment()
                if self.enabled && self.groups == nil && !self.isMoving { await self.initializeCollection() }
                if self.enabled && !self.isMoving && !self.bar.isMenuOpen {
                    if self.editing && NSApp.isActive && self.settingsPage.needsPreview && !self.collapsed { await self.refresh() }
                    else { await self.refreshNativeCollection() }
                }
                if self.autoHide && !self.bar.isMenuOpen && !self.editing && !self.collapsed && self.enabled && !self.isMoving && !self.layoutPending &&
                    Date().timeIntervalSince(self.lastExpanded) >= 10 && NSEvent.pressedMouseButtons == 0 {
                    let mouse = NSEvent.mouseLocation
                    let atMenu = NSScreen.screens.contains { $0.frame.contains(mouse) && mouse.y > $0.frame.maxY - 40 }
                    if !atMenu { self.setCollapsed(true) }
                }
            }
        }
    }

    func updateEnvironment() {
        trusted = AXIsProcessTrusted()
        screenCaptureTrusted = CGPreflightScreenCaptureAccess()
        let knownManagers = ["com.jordanbaird.Ice", "com.surteesstudios.Bartender", "com.surteesstudios.Bartender-setapp",
                             "com.dwarvesv.minimalbar", "com.jordanbaird.Ice2", "com.teddy.ice-2"]
        conflictingApps = NSWorkspace.shared.runningApplications.filter { app in
            let id = app.bundleIdentifier ?? ""
            let name = app.localizedName?.lowercased() ?? ""
            return knownManagers.contains(id) || ["ice", "ice 2", "thaw", "hidden bar", "bartender 5", "bartender 6"].contains(name)
        }.map { $0.localizedName ?? "其他菜单栏管理器" }
        if !setupFlow.shouldManage && enabled {
            disable(persist: false)
            // Bring the required step back if permission is revoked or a manager starts.
            bar.onOpen?()
        } else if setupFlow.shouldManage && !enabled {
            activateManagement()
        }
    }

    func enable() {
        updateEnvironment()
        guard stage == .arrangement else { return }
        wantsManagement = true
        UserDefaults.standard.set(true, forKey: "enabled")
        if !enabled { activateManagement() }
    }

    private func activateManagement() {
        guard setupFlow.shouldManage, !enabled else { return }
        bar.enable()
        editorToggle = bar.toggle
        enabled = true
        desiredCollapsed = !editing
        collapsed = false
        alwaysCollapsed = false
        UserDefaults.standard.set(true, forKey: "enabled")
        lastExpanded = Date()
        report("在常驻和收起栏之间拖动图标；同一栏内拖动调整顺序。")
        Task { try? await Task.sleep(nanoseconds: 350_000_000); await refresh() }
    }

    func disable(persist: Bool = true) {
        generation += 1
        moveTask?.cancel()
        toggleTarget = nil
        collapseCompletion = nil
        bar.disable()
        editorToggle = nil
        enabled = false
        desiredCollapsed = false
        collapsed = false
        alwaysCollapsed = false
        items = []
        preview = nil
        previewError = nil
        iconCache = [:]
        dividerX = nil
        groups = nil
        layoutPending = false
        collectionRecovery = CollectionRecovery()
        draggedID = nil
        editorDrag = nil
        message = nil
        messageIsError = false
        if persist {
            wantsManagement = false
            UserDefaults.standard.set(false, forKey: "enabled")
        }
    }

    func beginEditing() {
        collapseCompletion = nil
        if !editing {
            restoreCollapsed = desiredCollapsed
            if settingsPage == .spacing { spacing.reload() }
        }
        editing = true
        setCollapsed(false)
        Task { await refresh() }
    }

    @discardableResult
    func endEditing(collapse: Bool = false, onCollapsed: (() -> Void)? = nil) -> Bool {
        guard !enabled || groups != nil else {
            report("正在读取图标分组，请稍后再收起。", error: true)
            return false
        }
        editing = false
        collapseCompletion = onCollapsed
        pausePreview()
        draggedID = nil
        editorDrag = nil
        if enabled {
            setCollapsed(restoreCollapsed || collapse || collapsed)
        } else {
            let completion = collapseCompletion
            collapseCompletion = nil
            completion?()
        }
        lastExpanded = Date()
        return true
    }

    func toggle() {
        guard enabled, !isMoving || toggleTarget != nil else { return }
        setCollapsed(!(toggleTarget ?? collapsed))
    }

    func retryArrangement() { repairArrangement() }
    func cancelArrangement() {
        collectionRecovery.markAttempted()
        moveTask?.cancel()
    }

    private func setCollapsed(_ value: Bool) {
        guard enabled else { return }
        desiredCollapsed = value
        if toggleTarget != nil { toggleTarget = value; return }
        guard !isMoving else { return }
        // Refresh the active host before choosing a display.
        // A scroll on another screen must not require a preceding click to do so.
        _ = bar.controls(in: ItemWindow.readMenuBar())
        let hideAlways = !editing || value
        if !layoutPending && value == collapsed && hideAlways == alwaysCollapsed {
            let completion = collapseCompletion; collapseCompletion = nil; completion?()
            return
        }
        guard groups != nil else {
            report("正在读取图标分组，请稍后再收起。", error: true)
            return
        }
        generation += 1
        let version = generation
        toggleTarget = value
        isMoving = true
        let started = ProcessInfo.processInfo.systemUptime
        moveTask = Task {
            defer {
                toggleLog.notice("toggle finished ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public) collapsed=\(self.collapsed, privacy: .public) always=\(self.alwaysCollapsed, privacy: .public)")
                toggleTarget = nil; isMoving = false; moveTask = nil
                if !collapsed { lastExpanded = Date() }
                Task { await self.refresh() }
            }
            do {
                while let target = toggleTarget {
                    let hideAlways = !editing || target
                    let displayID = bar.displayID
                    var actual = try await readCollectionArrangement(version: version)
                    guard bar.displayID == displayID, let groups,
                          let divider = actual.first(where: { $0.id == MenuGroups.dividerID }),
                          let toggle = actual.first(where: { $0.id == MenuGroups.toggleID }) else { throw ArrangementFailure.changed }
                    let liveGroups = groups.includingNewItems(actual, divider: divider, toggle: toggle,
                        saved: UserDefaults.standard.dictionary(forKey: "menuGroups") as? [String: [String]] ?? [:])
                    // When closing the editor, protect the always-hidden group
                    // before trying to tuck an independently misplaced ordinary group.
                    // Revealing the ordinary group remains the first step on expand.
                    let boundaries = target ? [(MenuGroups.alwaysDividerID, hideAlways), (MenuGroups.dividerID, target)] :
                        [(MenuGroups.dividerID, target), (MenuGroups.alwaysDividerID, hideAlways)]
                    for (boundaryID, hidden) in boundaries {
                        let always = boundaryID == MenuGroups.alwaysDividerID
                        let previous = always ? alwaysCollapsed : collapsed
                        let length = always ? bar.alwaysDividerLength : bar.dividerLength
                        if hidden != previous || CollectionTransition.needsResize(groups: liveGroups, collapsed: hidden,
                            actual: actual, boundaryID: boundaryID, length: length) {
                            actual = try await resizeCollection(groups: liveGroups, target: hidden,
                                boundaryID: boundaryID, actual: actual, version: version)
                            if always { alwaysCollapsed = hidden }
                            else { collapsed = hidden; bar.setPresentation(collapsed: hidden) }
                        }
                    }
                    try Task.checkCancellation()
                    guard version == generation, enabled else { throw ArrangementFailure.changed }
                    items = actual.filter { !MenuGroups.controlIDs.contains($0.id) }
                    self.groups = liveGroups.followingNativeOrder(actual)
                    saveGroups(items: actual)
                    layoutPending = (try? CollectionTransition.validateNative(groups: liveGroups, actual: actual)) == nil
                    if toggleTarget == target { break }
                }
                report(layoutPending ? "原分组已保留，部分图标实际位置不一致，可主动整理。" : collapsed ? "收纳组已收起。" : "收纳组已在顶部菜单栏展开。", error: layoutPending)
                let completion = collapseCompletion; collapseCompletion = nil; completion?()
            } catch {
                toggleLog.notice("toggle failed: \(error.localizedDescription, privacy: .public)")
                collapseCompletion = nil
                guard version == generation, enabled else { return }
                layoutPending = true
                collectionRecovery.markAttempted()
                report(Task.isCancelled ? "切换已取消，分组记录已保留。" : "\(error.localizedDescription) 分组记录已保留，可展开后主动整理。", error: true)
            }
        }
    }

    private func resizeCollection(groups: MenuGroups, target: Bool, boundaryID: String,
                                  actual: [MenuItem], version: Int) async throws -> [MenuItem] {
        let displayID = bar.displayID
        let always = boundaryID == MenuGroups.alwaysDividerID
        let wasHidden = (always ? bar.alwaysDividerLength : bar.dividerLength) > 1
        do {
            return try await CollectionTransition.perform(groups: groups, collapsed: target, actual: actual, boundaryID: boundaryID,
                read: {
                    guard self.bar.displayID == displayID else { throw ArrangementFailure.changed }
                    return try await self.readCollectionArrangement(version: version, identities: actual)
                }, resizeBoundary: { hidden, current in
                    guard self.generation == version, self.enabled, self.bar.displayID == displayID,
                          let boundary = current.first(where: { $0.id == boundaryID }) else { throw ArrangementFailure.changed }
                    let old = always ? self.bar.alwaysDividerLength : self.bar.dividerLength
                    if always { self.bar.setAlwaysBoundaryHidden(hidden) } else { self.bar.setBoundaryHidden(hidden) }
                    let new = always ? self.bar.alwaysDividerLength : self.bar.dividerLength
                    return boundary.frame.width + new - old
                })
        } catch {
            // Undo only this resize. Failure in the ordinary group must not
            // reveal the independent always-hidden group.
            if generation == version, enabled {
                if always { bar.setAlwaysBoundaryHidden(wasHidden) } else { bar.setBoundaryHidden(wasHidden) }
            }
            throw error
        }
    }

    /// Only the explicit editor recovery button can enter this moving transaction.
    private func repairArrangement() {
        guard editing, enabled, !isMoving, let groups else { return }
        collectionRecovery.markAttempted()
        bar.revealAll(); collapsed = false; alwaysCollapsed = false
        generation += 1
        let version = generation
        isMoving = true
        report("正在恢复收纳区域…")
        moveTask = Task {
            defer {
                isMoving = false; moveTask = nil; lastExpanded = Date()
                Task {
                    guard self.generation == version else { return }
                    await self.refresh()
                    if self.generation == version && !self.layoutPending {
                        self.setCollapsed(self.desiredCollapsed)
                    }
                }
            }
            do {
                let actual = try await readArrangement(version: version)
                guard let divider = actual.first(where: { $0.id == MenuGroups.dividerID }),
                      let toggle = actual.first(where: { $0.id == MenuGroups.toggleID }) else { throw ArrangementFailure.changed }
                let native = groups.includingNewItems(actual, divider: divider, toggle: toggle,
                    saved: UserDefaults.standard.dictionary(forKey: "menuGroups") as? [String: [String]] ?? [:]).followingNativeOrder(actual)
                let repaired: [MenuItem]
                if let boundaries = try await repairBoundaries(groups: native, actual: actual, version: version) {
                    repaired = boundaries
                } else {
                    let ignored = CollectionTransition.systemExemptions(actual)
                    repaired = try await arrange(expected: native.nativeOrder(available: Set(actual.map(\.id))).filter { !ignored.contains($0) },
                                                 ignoringIDs: ignored, version: version)
                }
                try CollectionTransition.validateNative(groups: native, actual: repaired)
                guard !Task.isCancelled, version == generation, enabled else { return }
                items = repaired.filter { !MenuGroups.controlIDs.contains($0.id) }
                self.groups = native.followingNativeOrder(repaired)
                saveGroups(items: repaired)
                layoutPending = false
                report("分组排列已就绪。")
            } catch {
                guard version == generation, enabled else { return }
                layoutPending = true
                if !Task.isCancelled, case ArrangementFailure.observation = error {
                    collectionRecovery = CollectionRecovery()
                    report(error.localizedDescription)
                    return
                }
                report(Task.isCancelled ? "恢复已取消，菜单栏保持展开，可手动重试。" : "\(error.localizedDescription) 菜单栏保持展开，请手动重试恢复。", error: true)
            }
        }
    }

    private func repairBoundaries(groups: MenuGroups, actual: [MenuItem], version: Int) async throws -> [MenuItem]? {
        let displayID = bar.displayID
        return try await CollectionBoundaryRepair.perform(groups: groups, actual: actual,
            read: {
                guard self.bar.displayID == displayID else { throw ArrangementFailure.changed }
                return try await self.readCollectionArrangement(version: version, identities: actual)
            }, move: { source, target, placement in
                guard self.enabled, self.generation == version, self.bar.displayID == displayID else { throw ArrangementFailure.changed }
                try await self.moveAndAcknowledge(source: source, target: target, placement: placement, version: version)
            })
    }

    private func readCollectionArrangement(version: Int, identities: [MenuItem]? = nil) async throws -> [MenuItem] {
        let known = (identities ?? items).filter { !MenuGroups.controlIDs.contains($0.id) }
        let started = ProcessInfo.processInfo.systemUptime
        guard !Task.isCancelled, generation == version, enabled, trusted, screenCaptureTrusted,
              let displayID = bar.displayID else { throw ArrangementFailure.changed }
        // Enumerate once off the UI thread. Reuse this snapshot for both controls
        // and item identities instead of making up to five WindowServer queries.
        let snapshot = await Task.detached(priority: .userInitiated) { ItemWindow.readMenuBar() }.value
        guard !Task.isCancelled, generation == version, enabled, bar.displayID == displayID else {
            throw ArrangementFailure.changed
        }
        let controls = bar.controls(in: snapshot)
        guard controls.contains(where: { $0.id == MenuGroups.dividerID }),
              controls.contains(where: { $0.id == MenuGroups.alwaysDividerID }),
              let toggle = controls.first(where: { $0.id == MenuGroups.toggleID }) else { throw ArrangementFailure.changed }
        editorToggle = toggle
        let otherDisplays = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  number.uint32Value != displayID else { return nil }
            return CGDisplayBounds(number.uint32Value)
        }
        let controlIDs = Set(controls.compactMap { $0.window?.id })
        let windows = MenuItemDiscovery.removingInactiveReplicas(CollectionSnapshot.candidates(windows: snapshot, items: known), items: known).filter { window in
            !controlIDs.contains(window.id) && !window.isTuckBarControl &&
            abs(window.frame.midY - toggle.frame.midY) < 4 &&
            !otherDisplays.contains(where: { display in display.contains(window.frame) })
        }
        if let current = CollectionSnapshot.resolve(items: known, windows: windows) {
            toggleLog.notice("window snapshot ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public)")
            return current + controls
        }
        let knownIDs = Set(known.compactMap { $0.window?.id })
        let unknown = windows.filter { !knownIDs.contains($0.id) }.map { "\($0.id):\($0.frame.minX):\($0.frame.width)" }.joined(separator: ",")
        let missing = items.compactMap { $0.window }.filter { old in !windows.contains { $0.id == old.id } }.map { String($0.id) }.joined(separator: ",")
        toggleLog.notice("snapshot unknown=\(unknown, privacy: .public) missing=\(missing, privacy: .public)")
        toggleLog.notice("snapshot fallback ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public) missingWindows=\(self.items.filter { $0.window == nil }.count, privacy: .public)")
        let result = MenuItemDiscovery.preservingIdentities(try await readArrangement(version: version), known: known)
        toggleLog.notice("full discovery ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public)")
        return result
    }

    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(options)
        if !trusted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        updateEnvironment()
    }

    func requestScreenCapturePermission() {
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        if !CGPreflightScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        updateEnvironment()
    }

    func pausePreview() {
        // A synthetic menu-bar drag may temporarily deactivate the editor.
        guard !isMoving else { return }
        generation += 1
        // Pausing capture must not erase the last useful foreground preview.
        // Keep it visibly identified as cached until the next active refresh.
        if var snapshot = preview {
            snapshot.cachedIDs.formUnion((snapshot.items + snapshot.controls).map(\.id))
            preview = snapshot
        }
    }

    private func descriptors() -> [AppDescriptor] {
        NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.isFinishedLaunching && $0.processIdentifier != getpid() && ($0.activationPolicy != .prohibited || ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.TextInputMenuAgent", "com.apple.Spotlight", "com.apple.screencaptureui"].contains($0.bundleIdentifier ?? ""))
        }.map { AppDescriptor(pid: $0.processIdentifier, name: $0.localizedName ?? "应用", bundleID: $0.bundleIdentifier ?? "") }
    }

    private func scan() async -> ScanResult {
        let known = items
        let result = await reader.scan(apps: descriptors())
        return ScanResult(items: MenuItemDiscovery.preservingIdentities(result.items, known: known), timedOutPIDs: result.timedOutPIDs)
    }

    private func onCurrentBar(_ all: [MenuItem]) -> [MenuItem] {
        guard let divider = bar.divider, let display = bar.display else { return [] }
        let otherDisplays = NSScreen.screens.compactMap {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDisplayBounds($0.uint32Value) }
        }.filter { $0 != display }
        return LayoutRules.ordered(all.filter { item in
            abs(item.frame.midY - divider.frame.midY) < 4 && !otherDisplays.contains(where: { $0.contains(item.frame) })
        })
    }

    func refresh() async {
        guard trusted, screenCaptureTrusted, enabled, editing, NSApp.isActive,
              settingsPage.needsPreview, !collapsed, !isRefreshing, !isMoving, draggedID == nil else { return }
        isRefreshing = true
        let version = generation
        defer { isRefreshing = false }
        let result = await scan()
        guard version == generation, enabled, editing, !collapsed, draggedID == nil else { return }
        guard result.isComplete(known: items) else { collectionRecovery.invalidateObservation(); return }
        spacingUnresolved = SpacingReloader.unresolvedNames(for: result.items)
        let candidate = onCurrentBar(result.items)
        guard let divider = bar.divider, let toggle = bar.toggle,
              let display = bar.display, let displayID = bar.displayID else {
            preview = nil
            previewError = PreviewFailure.unavailable.localizedDescription
            return
        }
        // Use the same complete control snapshot for capture and validation.
        let captureControls = [divider, toggle] + [bar.alwaysDivider].compactMap { $0 }
        guard let geometry = PreviewGeometry.make(items: candidate, controls: captureControls, display: display, notch: bar.notch) else {
            preview = nil
            previewError = PreviewFailure.unavailable.localizedDescription
            return
        }
        let stillCurrent = { self.generation == version && self.enabled && self.editing && NSApp.isActive &&
            self.settingsPage.needsPreview && !self.collapsed && self.draggedID == nil && !self.isMoving }
        var capturedImage: NSImage?
        var captureProblem: String?
        do {
            let image = try await MenuBarCapture.image(in: geometry.bounds, displayID: displayID)
            capturedImage = NSImage(cgImage: image, size: geometry.bounds.size)
        } catch { captureProblem = "部分图像暂时不可用，可悬停识别图标或稍后刷新。" }
        guard stillCurrent() else { return }
        let needsWindowImage = candidate.filter { capturedImage == nil || !geometry.visibleIDs.contains($0.id) }
        let recovered = await MenuBarCapture.recoverIcons(for: needsWindowImage, shouldContinue: stillCurrent)
        guard stillCurrent() else { return }
        let after = await scan()
        guard stillCurrent() else { return }
        guard after.isComplete(known: items) else { collectionRecovery.invalidateObservation(); return }
        let current = onCurrentBar(after.items)
        let controls = [bar.alwaysDivider, bar.divider, bar.toggle].compactMap { $0 }
        guard bar.displayID == displayID, bar.display == display, CGPreflightScreenCaptureAccess() else {
            previewError = "菜单栏位置正在变化，正在等待稳定后刷新…"
            return
        }
        let captured = MenuBarPreview(image: capturedImage, geometry: geometry, items: candidate,
                                      controls: captureControls, displayID: displayID, capturedAt: Date(), itemImages: recovered)
        var snapshot = MenuBarPreview(image: nil, geometry: geometry, items: current,
                                      controls: controls, displayID: displayID, capturedAt: Date())
        let imageItems = current + controls.filter { $0.id == MenuGroups.toggleID }
        iconCache = iconCache.filter { key, _ in imageItems.contains(where: { $0.id == key }) }
        for item in imageItems {
            if let before = (candidate + [toggle]).first(where: { $0.id == item.id }),
               PreviewGeometry.sameLayout([before], [item]), let image = captured.icon(for: before) {
                snapshot.itemImages[item.id] = image
                iconCache[item.id] = (item.window?.id, image)
            } else if let cached = iconCache[item.id], cached.windowID == item.window?.id {
                snapshot.itemImages[item.id] = cached.image
                snapshot.cachedIDs.insert(item.id)
            }
        }
        if let image = captured.validatedImage(for: current, controls: controls) {
            snapshot = MenuBarPreview(image: image, geometry: geometry, items: current, controls: controls,
                                      displayID: displayID, capturedAt: captured.capturedAt,
                                      itemImages: snapshot.itemImages, cachedIDs: snapshot.cachedIDs)
        }
        _ = collectionRecovery.accept(candidate + captureControls, complete: true,
            canAccept: !isMoving && draggedID == nil && editorDrag == nil && !bar.isMenuOpen && NSEvent.pressedMouseButtons == 0)
        guard adoptCollection(current, divider: controls.first { $0.id == MenuGroups.dividerID } ?? divider,
            toggle: controls.first { $0.id == MenuGroups.toggleID } ?? toggle, controls: controls) else { return }
        preview = snapshot
        previewError = captureProblem ?? (snapshot.image == nil ? "菜单栏位置正在变化，请稍后重新读取。" : nil)
    }

    // Login startup and the general page need membership, but no screen images.
    private func initializeCollection() async {
        guard trusted, screenCaptureTrusted, enabled, groups == nil, !isRefreshing, !isMoving else { return }
        isRefreshing = true
        let version = generation
        defer { isRefreshing = false }
        let result = await scan()
        guard version == generation, enabled, groups == nil, !isMoving,
              let divider = bar.divider, let toggle = bar.toggle, let always = bar.alwaysDivider else { return }
        let current = onCurrentBar(result.items)
        guard adoptCollection(current, divider: divider, toggle: toggle, controls: [always, divider, toggle],
                              complete: result.isComplete(known: items)) else { return }
        if !editing && !isMoving { setCollapsed(desiredCollapsed) }
    }

    // Background discovery needs current identities and coordinates, never images.
    private func refreshNativeCollection() async {
        guard enabled, groups != nil, !isRefreshing, !isMoving else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let version = generation
        guard let actual = try? await readCollectionArrangement(version: version),
              generation == version, !isMoving,
              let divider = actual.first(where: { $0.id == MenuGroups.dividerID }),
              let toggle = actual.first(where: { $0.id == MenuGroups.toggleID }) else {
            collectionRecovery.invalidateObservation(); return
        }
        adoptCollection(actual.filter { !MenuGroups.controlIDs.contains($0.id) }, divider: divider, toggle: toggle,
                        controls: actual.filter { MenuGroups.controlIDs.contains($0.id) })
    }

    @discardableResult
    private func adoptCollection(_ current: [MenuItem], divider: MenuItem, toggle: MenuItem,
                                 controls: [MenuItem], complete: Bool = true) -> Bool {
        let all = current + controls
        let canAccept = !isMoving && draggedID == nil && editorDrag == nil &&
            !bar.isMenuOpen && NSEvent.pressedMouseButtons == 0
        guard collectionRecovery.accept(all, complete: complete, canAccept: canAccept) else { return false }
        let initializing = groups == nil
        let saved = UserDefaults.standard.dictionary(forKey: "menuGroups") as? [String: [String]] ?? [:]
        let native = (groups?.includingNewItems(all, divider: divider, toggle: toggle, saved: saved) ??
            MenuGroups.initial(items: all, divider: divider, toggle: toggle, saved: saved)).followingNativeOrder(all)
        var needsRepair = false
        do {
            try CollectionTransition.validateNative(groups: native, actual: all)
        } catch ArrangementFailure.layout { needsRepair = true }
        catch { collectionRecovery.invalidateObservation(); return false }
        let presentationPending = desiredCollapsed != collapsed || (!editing || desiredCollapsed) != alwaysCollapsed ||
            CollectionTransition.needsResize(groups: native, collapsed: desiredCollapsed, actual: all,
                boundaryID: MenuGroups.dividerID, length: bar.dividerLength) ||
            CollectionTransition.needsResize(groups: native, collapsed: !editing || desiredCollapsed, actual: all,
                boundaryID: MenuGroups.alwaysDividerID, length: bar.alwaysDividerLength)
        let wasPending = layoutPending
        items = current
        editorToggle = toggle
        dividerX = divider.frame.midX
        groups = native
        saveGroups(items: all)
        layoutPending = needsRepair || presentationPending
        if needsRepair && !wasPending { report("原分组已保留，部分图标实际位置不一致，可主动整理。", error: true) }
        else if !layoutPending && (initializing || wasPending) && !messageIsError { report("已核对图标分组与原生位置。") }
        // Observation can only reconcile boundary widths. Native icon and
        // separator moves belong exclusively to explicit editor operations.
        if collectionRecovery.shouldUpdatePresentation(needed: !needsRepair && presentationPending) {
            setCollapsed(desiredCollapsed)
        }
        return true
    }

    func move(_ sourceID: String, to placement: Placement, section requestedSection: MenuSection? = nil) {
        draggedID = nil
        editorDrag = nil
        guard canArrange, let groups else {
            report("当前无法整理，请等待操作完成或刷新后重试。", error: true)
            return
        }
        let destination: MenuSection
        if let requestedSection { destination = requestedSection }
        else if placement.targetID == MenuGroups.dividerID {
            switch placement { case .before: destination = .hidden; case .after: destination = .visible }
        } else { destination = groups.hidden.contains(placement.targetID) ? .hidden : .visible }
        guard var proposed = groups.moving(sourceID, to: placement, section: destination) else {
            report("图标已经在这个位置，或目标已变化。"); return
        }
        let shownPreview = preview
        bar.revealAll(); collapsed = false; alwaysCollapsed = false
        generation += 1
        let version = generation
        isMoving = true
        report("正在调整分组，其他图标的归属保持不变…")
        toggleLog.notice("editor drop source=\(sourceID, privacy: .public) target=\(placement.targetID, privacy: .public) section=\(destination.rawValue, privacy: .public)")
        moveTask = Task {
            defer {
                isMoving = false; moveTask = nil
                Task { await self.refresh() }
            }
            var phase = "read"
            do {
                var all = try await readCollectionArrangement(version: version)
                guard let source = all.first(where: { $0.id == sourceID }),
                      let shown = ((shownPreview?.items ?? []) + (shownPreview?.controls ?? [])).first(where: { $0.id == sourceID }),
                      source.window?.id == shown.window?.id,
                      shownPreview?.displayID == bar.displayID else { throw ArrangementFailure.changed }
                guard destination == .visible || source.canHide else {
                    report("这个组件不能收起，只能放在常驻栏。", error: true); return
                }
                guard let divider = all.first(where: { $0.id == MenuGroups.dividerID }),
                      let toggle = all.first(where: { $0.id == MenuGroups.toggleID }) else { throw ArrangementFailure.changed }
                let liveGroups = groups.includingNewItems(all, divider: divider, toggle: toggle,
                    saved: UserDefaults.standard.dictionary(forKey: "menuGroups") as? [String: [String]] ?? [:])
                guard let rebased = liveGroups.moving(sourceID, to: placement, section: destination) else { throw ArrangementFailure.changed }
                proposed = rebased
                self.groups = liveGroups
                saveGroups(items: all)
                // An ordinary drop must not first normalize an unrelated empty
                // separator. Prepare boundaries only for a real partition issue
                // or when this drop activates an empty group.
                let activatesGroup = !liveGroups.unusedBoundaryIDs.subtracting(proposed.unusedBoundaryIDs).isEmpty
                if activatesGroup || (try? CollectionTransition.validateNative(groups: liveGroups, actual: all)) == nil {
                    phase = "boundary"
                    if let repaired = try await repairBoundaries(groups: liveGroups, actual: all, version: version) { all = repaired }
                }
                let plan = try ArrangementTransaction.singleEdit(groups: proposed, actual: all, sourceID: sourceID, placement: placement)
                toggleLog.notice("editor plan requested=\(String(describing: placement), privacy: .public) effective=\(String(describing: plan.first.placement), privacy: .public) ignored=\(plan.ignored.sorted().joined(separator: ","), privacy: .public) actual=\(LayoutRules.ordered(all).map(\.id).joined(separator: ","), privacy: .public) expected=\(plan.expected.joined(separator: ","), privacy: .public)")
                phase = "item"
                let actual = try await ArrangementTransaction.applySingle(expected: plan.expected, first: plan.first, actual: all.filter { !plan.ignored.contains($0.id) },
                    read: { try await self.readCollectionArrangement(version: version) },
                    move: { source, target, placement in
                        try await self.moveAndAcknowledge(source: source, target: target, placement: placement, version: version)
                    })
                phase = "validation"
                try CollectionTransition.validateNative(groups: proposed, actual: actual)
                guard !Task.isCancelled, version == generation, enabled else { return }
                items = actual.filter { !MenuGroups.controlIDs.contains($0.id) }
                self.groups = proposed.followingNativeOrder(actual)
                saveGroups(items: actual)
                layoutPending = false
                toggleLog.notice("editor committed source=\(sourceID, privacy: .public) section=\(destination.rawValue, privacy: .public)")
                report("已调整图标，并核对了受影响区域的实际位置。")
            } catch {
                toggleLog.notice("editor failed phase=\(phase, privacy: .public) source=\(sourceID, privacy: .public): \(error.localizedDescription, privacy: .public)")
                guard version == generation, enabled else { return }
                // Do not infer new membership from a partially completed native drag.
                layoutPending = true
                collectionRecovery.markAttempted()
                report(Task.isCancelled ? "调整已取消，分组归属未改变。" : "\(error.localizedDescription) 分组归属未改变；请重试整理。", error: true)
            }
        }
    }

    private func readArrangement(version: Int) async throws -> [MenuItem] {
        guard !Task.isCancelled, generation == version, enabled, trusted, screenCaptureTrusted,
              let displayID = bar.displayID else { throw ArrangementFailure.changed }
        let result = await scan()
        guard !Task.isCancelled, generation == version, enabled,
              AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(), bar.displayID == displayID,
              let divider = bar.divider, let toggle = bar.toggle else { throw ArrangementFailure.changed }
        guard result.isComplete(known: items) else { throw ArrangementFailure.observation }
        return onCurrentBar(result.items) + [bar.alwaysDivider, divider, toggle].compactMap { $0 }
    }

    private func arrange(expected: [String], first: ArrangementStep? = nil, ignoringIDs: Set<String> = [], version: Int) async throws -> [MenuItem] {
        guard expected.contains(MenuGroups.dividerID), expected.contains(MenuGroups.toggleID) else { throw ArrangementFailure.changed }
        let displayID = bar.displayID
        var latest: [MenuItem] = []
        _ = try await ArrangementTransaction.applyLocal(expected: expected, first: first, read: {
            guard self.bar.displayID == displayID else { throw ArrangementFailure.changed }
            latest = try await self.readCollectionArrangement(version: version)
            return latest.filter { !ignoringIDs.contains($0.id) }
        }, move: { source, target, placement in
            guard self.bar.displayID == displayID else { throw ArrangementFailure.changed }
            try await self.moveAndAcknowledge(source: source, target: target, placement: placement, version: version)
        })
        return latest
    }

    private func moveAndAcknowledge(source: MenuItem, target: MenuItem, placement: Placement, version: Int) async throws {
        let displayID = bar.displayID
        toggleLog.notice("native move source=\(source.id, privacy: .public) window=\(source.window?.id ?? 0, privacy: .public) owner=\(source.window?.ownerPID ?? 0, privacy: .public) target=\(target.id, privacy: .public)")
        toggleLog.notice("native identities source={\(source.arrangementDescription, privacy: .public)} target={\(target.arrangementDescription, privacy: .public)} placement=\(String(describing: placement), privacy: .public)")
        try await moveNative(source: source, target: target, placement: placement)
        _ = try await NativeLayoutAcknowledgement.wait(source: source, target: target, placement: placement) {
            guard self.enabled, self.generation == version, self.bar.displayID == displayID else { throw ArrangementFailure.changed }
            return try await self.readCollectionArrangement(version: version)
        }
    }

    private func moveNative(source: MenuItem, target: MenuItem, placement: Placement) async throws {
        guard let display = bar.display else { throw ArrangementFailure.changed }
        if let problem = LayoutRules.validate(source: source, target: target, display: display, windowAddressed: true) {
            throw NSError(domain: "TuckBar.Arrangement", code: 1, userInfo: [NSLocalizedDescriptionKey: problem])
        }
        try await WindowDragDriver.move(source: source, target: target, placement: placement)
    }

    private func saveGroups(items: [MenuItem]) {
        guard let groups else { return }
        let previous = UserDefaults.standard.dictionary(forKey: "menuGroups") as? [String: [String]] ?? [:]
        UserDefaults.standard.set(groups.saved(items: items, preserving: previous), forKey: "menuGroups")
    }

    func editorItems(in section: MenuSection) -> [MenuItem] {
        switch section {
        case .visible: return visibleItems
        case .hidden: return hiddenItems
        case .disabled: return (groups?.alwaysHidden ?? []).compactMap { id in editorItems.first { $0.id == id } }
        }
    }

    func editorItem(_ id: String) -> MenuItem? {
        MenuSection.allCases.lazy.flatMap { self.editorItems(in: $0) }.first { $0.id == id }
    }

    func editorImage(for item: MenuItem) -> NSImage? {
        preview?.icon(for: item) ?? iconCache[item.id]?.image
    }

    func canDisable(_ item: MenuItem) -> Bool { item.canHide && item.canMove }

    func commitEditorDrop(_ drag: EditorDrag) {
        editorDrag = nil; draggedID = nil
        guard canArrange, let section = drag.destination, let source = editorItem(drag.sourceID),
              drag.accepts(section, canHide: source.canHide) else {
            toggleLog.notice("editor rejected source=\(drag.sourceID, privacy: .public) available=\(self.canArrange, privacy: .public) destination=\(drag.destination?.rawValue ?? "none", privacy: .public) sourcePresent=\(self.editorItem(drag.sourceID) != nil, privacy: .public)")
            return
        }
        let remaining = editorItems(in: section).filter { $0.id != source.id }
        let index = min(max(0, drag.index), remaining.count)
        let placement: Placement
        if index < remaining.count { placement = .before(remaining[index].id) }
        else if let last = remaining.last { placement = .after(last.id) }
        else { placement = section.placement }
        move(source.id, to: placement, section: section)
    }

    func applySpacing(restoring: Bool = false) {
        guard canArrange, !spacing.refreshing,
              let value = restoring ? spacing.original : spacing.target else { return }
        if spacing.save(value) { reopenSpacingApplications() }
    }

    func reopenSpacingApplications(retry: Bool = false) {
        guard canArrange, !spacing.refreshing, !spacing.hasDraft,
              let value = retry ? spacing.receipt?.value : spacing.snapshot?.host else { return }
        editorDrag = nil; draggedID = nil
        isMoving = true
        generation += 1
        let version = generation
        saveGroups(items: editorItems)
        moveTask = Task {
            defer {
                if !restartingSelf {
                    isMoving = false; moveTask = nil
                    Task {
                        await self.initializeCollection()
                        await self.refresh()
                    }
                }
            }
            do {
                let targets: [SpacingRefreshTarget]
                if retry {
                    targets = spacing.receipt?.pending ?? []
                } else {
                    let fresh = await scan()
                    guard version == generation, enabled, !Task.isCancelled else { throw CancellationError() }
                    targets = SpacingReloader.targets(for: fresh.items)
                    spacingUnresolved = SpacingReloader.unresolvedNames(for: fresh.items)
                }
                try Task.checkCancellation()
                guard !targets.isEmpty else { throw SpacingReloadFailure(reason: "尚未识别到可刷新的菜单栏应用，请重新读取后再试。") }
                try spacing.beginRefresh(value, targets: targets, retry: retry)
                // Persist component records before any process changes.
                // Relaunch uses ordinary observation, without a repair task.
                guard UserDefaults.standard.synchronize() else {
                    throw SpacingReloadFailure(reason: "无法保存图标分组恢复状态，尚未重开应用。")
                }
                bar.revealAll(); collapsed = false; alwaysCollapsed = false
                try await spacing.refreshApplications()
                guard enabled, version == generation else { spacing.finishRefresh(); return }
                // PID/window IDs can change. Rebuild membership using persisted component keys.
                groups = nil; items = []; preview = nil; iconCache = [:]
                layoutPending = true
                if try spacing.prepareSelfRelaunch() {
                    restartingSelf = true
                    NSApp.terminate(nil)
                } else { spacing.finishRefresh() }
            } catch {
                if spacing.refreshing { groups = nil; items = []; preview = nil; iconCache = [:]; layoutPending = true }
                spacing.fail(Task.isCancelled ? "已停止后续刷新，未完成的应用可稍后重试。" : error.localizedDescription)
            }
        }
    }

    func placeInSection(_ item: MenuItem, hidden: Bool) {
        move(item.id, to: hidden ? .before("tuckbar.divider") : .after("tuckbar.divider"))
    }

    func report(_ text: String, error: Bool = false) {
        if error { toggleLog.notice("operation failed: \(text, privacy: .public)") }
        message = text; messageIsError = error
    }

    func shutdown() {
        if !restartingSelf { spacing.endAdjustmentBatch() }
        timer?.invalidate(); bar.disable()
    }
}
