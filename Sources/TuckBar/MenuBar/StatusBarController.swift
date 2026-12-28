import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private var toggleItem: NSStatusItem?
    private var dividerItem: NSStatusItem?
    private var alwaysDividerItem: NSStatusItem?
    private var hosts: [String: ItemWindow] = [:]
    private var triggers = CollectionTriggerPreferences()
    private var globalScrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var scrollGesture = MenuBarScrollGesture()
    private var scrollDisplay: CGRect?
    var onSetCollapsed: ((Bool) -> Void)?
    var onToggle: (() -> Void)?
    var onOpen: (() -> Void)?
    var onDisable: (() -> Void)?
    private(set) var isMenuOpen = false
    private(set) var collapsed = false
    var enabled: Bool { toggleItem != nil }
    var dividerLength: CGFloat { dividerItem?.length ?? 1 }
    var alwaysDividerLength: CGFloat { alwaysDividerItem?.length ?? 1 }

    func enable() {
        guard !enabled else { return }
        let toggle = NSStatusBar.system.statusItem(withLength: 26)
        toggle.autosaveName = "TuckBar.Toggle"
        toggle.behavior = []
        toggle.button?.target = self
        toggle.button?.action = #selector(clicked)
        toggle.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        toggle.button?.setAccessibilityLabel(L10n.t("收纳栏"))
        toggleItem = toggle

        let divider = NSStatusBar.system.statusItem(withLength: 1)
        divider.autosaveName = "TuckBar.Divider"
        divider.behavior = []
        divider.button?.title = ""
        divider.button?.cell?.isEnabled = false
        divider.button?.isHighlighted = false
        divider.button?.image = nil
        divider.button?.setAccessibilityLabel(L10n.t("收起区域边界"))
        dividerItem = divider

        let always = NSStatusBar.system.statusItem(withLength: 1)
        always.autosaveName = "TuckBar.AlwaysHidden"
        always.behavior = []
        always.button?.title = ""
        always.button?.cell?.isEnabled = false
        always.button?.setAccessibilityLabel(L10n.t("完全隐藏区域边界"))
        alwaysDividerItem = always
        revealAll()
        updateScrollMonitoring()
    }

    func disable() {
        revealAll()
        for item in [alwaysDividerItem, dividerItem, toggleItem].compactMap({ $0 }) {
            let key = "NSStatusItem Preferred Position " + (item.autosaveName as String)
            let position = UserDefaults.standard.object(forKey: key)
            NSStatusBar.system.removeStatusItem(item)
            if let position { UserDefaults.standard.set(position, forKey: key) }
        }
        dividerItem = nil
        alwaysDividerItem = nil
        toggleItem = nil
        hosts = [:]
        updateScrollMonitoring()
    }

    func revealAll() {
        setBoundaryHidden(false)
        setAlwaysBoundaryHidden(false)
        setPresentation(collapsed: false)
    }

    func setBoundaryHidden(_ value: Bool) {
        // The divider grows leftward, pushing only items to its left offscreen.
        // This host caps the native window at 5000pt content + system padding.
        // Do not sum multiple displays into an unattainable target width.
        let length = value && enabled ? min(5000, NSScreen.screens.reduce(2000) { $0 + $1.frame.width }) : 1
        dividerItem?.button?.cell?.isEnabled = false
        dividerItem?.button?.isHighlighted = false
        if dividerItem?.length != length { dividerItem?.length = length }
        dividerItem?.button?.title = ""
    }

    func setAlwaysBoundaryHidden(_ value: Bool) {
        let length = value && enabled ? min(5000, NSScreen.screens.reduce(2000) { $0 + $1.frame.width }) : 1
        alwaysDividerItem?.button?.cell?.isEnabled = false
        alwaysDividerItem?.button?.isHighlighted = false
        if alwaysDividerItem?.length != length { alwaysDividerItem?.length = length }
    }

    func setPresentation(collapsed value: Bool) {
        collapsed = value && enabled
        toggleItem?.button?.image = collapsed ? BrandAssets.tuckedIcon : BrandAssets.expandedIcon
        toggleItem?.button?.imagePosition = .imageOnly
        toggleItem?.button?.setAccessibilityLabel(collapsed ? L10n.t("收纳栏：展开图标") : L10n.t("收纳栏：收起图标"))
        toggleItem?.button?.toolTip = triggers.click ? (collapsed ? L10n.t("点击展开图标；右键整理") : L10n.t("点击收起图标；右键整理")) : L10n.t("右键整理图标")
    }

    /// Reapplies localized labels and tooltips after the interface language changes.
    func refreshLanguage() {
        toggleItem?.button?.setAccessibilityLabel(L10n.t("收纳栏"))
        dividerItem?.button?.setAccessibilityLabel(L10n.t("收起区域边界"))
        alwaysDividerItem?.button?.setAccessibilityLabel(L10n.t("完全隐藏区域边界"))
        setPresentation(collapsed: collapsed)
    }

    var divider: MenuItem? { item(dividerItem, id: "tuckbar.divider", title: L10n.t("收起区域边界")) }
    var alwaysDivider: MenuItem? { item(alwaysDividerItem, id: MenuGroups.alwaysDividerID, title: L10n.t("完全隐藏区域边界")) }
    var toggle: MenuItem? { item(toggleItem, id: "tuckbar.toggle", title: L10n.t("收纳栏")) }

    var display: CGRect? {
        guard let screen = activeScreen else { return nil }
        return Self.quartz(screen.frame)
    }

    var displayID: CGDirectDisplayID? {
        (activeScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private var activeScreen: NSScreen? {
        if let toggle = hosts[MenuGroups.toggleID],
           let screen = NSScreen.screens.first(where: { Self.quartz($0.frame).contains(toggle.frame) }) { return screen }
        return toggleItem?.button?.window?.screen
    }

    var notch: CGRect? {
        guard let screen = activeScreen,
              screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        return Self.quartz(CGRect(x: left.maxX, y: screen.frame.maxY - screen.safeAreaInsets.top,
                                 width: right.minX - left.maxX, height: screen.safeAreaInsets.top))
    }

    func controls(in windows: [ItemWindow]) -> [MenuItem] {
        resolveHosts(in: windows)
        return [item(alwaysDividerItem, id: MenuGroups.alwaysDividerID, title: L10n.t("完全隐藏区域边界"), windows: windows),
         item(dividerItem, id: MenuGroups.dividerID, title: L10n.t("收起区域边界"), windows: windows),
         item(toggleItem, id: MenuGroups.toggleID, title: L10n.t("收纳栏"), windows: windows)].compactMap { $0 }
    }

    private func resolveHosts(in windows: [ItemWindow]) {
        hosts = StatusItemHosting.resolve(windows: windows, toggleLength: toggleItem?.length ?? 26,
                                          dividerLength: dividerItem?.length ?? 1,
                                          previousDivider: hosts[MenuGroups.dividerID],
                                          alwaysDividerLength: alwaysDividerLength, previousAlwaysDivider: hosts[MenuGroups.alwaysDividerID])
    }

    private func item(_ statusItem: NSStatusItem?, id: String, title: String, windows suppliedWindows: [ItemWindow]? = nil) -> MenuItem? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        let frame = Self.quartz(window.convertToScreen(button.convert(button.bounds, to: nil)))
        var result = MenuItem(id: id, pid: getpid(), bundleID: "local.tuckbar.preview", appName: "TuckBar", title: title, frame: frame)
        let snapshot = suppliedWindows ?? ItemWindow.readMenuBar()
        if suppliedWindows == nil { resolveHosts(in: snapshot) }
        if let host = hosts[id] {
            result.window = host; result.frame = host.frame
            return result
        }
        result.window = ItemWindow.match(result, in: snapshot)
        if let window = result.window { result.frame = window.frame }
        return result
    }

    private static func quartz(_ frame: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }

    func configureTriggers(_ preferences: CollectionTriggerPreferences) {
        triggers = preferences
        scrollGesture.reset()
        updateScrollMonitoring()
        setPresentation(collapsed: collapsed)
    }

    private func updateScrollMonitoring() {
        guard enabled && triggers.scroll else {
            if let globalScrollMonitor { NSEvent.removeMonitor(globalScrollMonitor) }
            if let localScrollMonitor { NSEvent.removeMonitor(localScrollMonitor) }
            globalScrollMonitor = nil; localScrollMonitor = nil
            scrollGesture.reset()
            return
        }
        if globalScrollMonitor == nil {
            globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handleScroll(event)
            }
        }
        if localScrollMonitor == nil {
            localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handleScroll(event)
                return event
            }
        }
    }

    private func handleScroll(_ event: NSEvent) {
        guard enabled, triggers.scroll, !isMenuOpen, NSEvent.pressedMouseButtons == 0,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            scrollGesture.reset(); return
        }
        let point = event.cgEvent?.location ?? Self.quartz(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
        guard let eventDisplay = MenuBarScrollRegion.display(at: point, displays: NSScreen.screens.map({ Self.quartz($0.frame) })) else {
            scrollGesture.reset(); scrollDisplay = nil; return
        }
        if scrollDisplay != eventDisplay { scrollGesture.reset(); scrollDisplay = eventDisplay }
        guard let target = scrollGesture.target(deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
            precise: event.hasPreciseScrollingDeltas, timestamp: event.timestamp,
            began: event.phase.contains(.began), ended: !event.phase.intersection([.ended, .cancelled]).isEmpty,
            momentum: !event.momentumPhase.isEmpty) else { return }
        // Check current visible replicas on the event's display, not the last
        // display used for arrangement. Read once per intent, not per scroll tick.
        guard MenuBarScrollRegion.contains(point, display: eventDisplay, windows: ItemWindow.readAll(),
                                           toggleLength: toggleItem?.length ?? 26) else {
            scrollGesture.reset(); return
        }
        onSetCollapsed?(target)
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: L10n.t("设置…"), action: #selector(openEditor), keyEquivalent: "").target = self
            menu.addItem(withTitle: collapsed ? L10n.t("展开图标") : L10n.t("收起图标"), action: #selector(toggleFromMenu), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: L10n.t("暂停收纳"), action: #selector(disableFromMenu), keyEquivalent: "").target = self
            menu.addItem(withTitle: L10n.t("退出 TuckBar"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            guard let toggleItem, let button = toggleItem.button else { return }
            // Let NSStatusItem choose the screen, edge and tracking geometry.
            // Detach after dismissal so the next left click remains a toggle.
            menu.delegate = self
            toggleItem.menu = menu
            button.performClick(nil)
        } else if triggers.click { onToggle?() }
    }
    func menuWillOpen(_ menu: NSMenu) { isMenuOpen = true }
    func menuDidClose(_ menu: NSMenu) {
        toggleItem?.menu = nil
        isMenuOpen = false
    }
    @objc private func openEditor() { DispatchQueue.main.async { self.onOpen?() } }
    @objc private func toggleFromMenu() { DispatchQueue.main.async { self.onToggle?() } }
    @objc private func disableFromMenu() { DispatchQueue.main.async { self.onDisable?() } }
}
