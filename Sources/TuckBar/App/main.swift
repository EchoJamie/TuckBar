import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var window: NSWindow?
    private var launchedAtLogin = false
    private var languageObserver: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        launchedAtLogin = LaunchContext.isLoginItem(NSAppleEventManager.shared().currentAppleEvent)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installMainMenu()
        languageObserver = NotificationCenter.default.addObserver(forName: .interfaceLanguageDidChange, object: nil,
                                                                 queue: .main) { [weak self] _ in
            Task { @MainActor in self?.languageDidChange() }
        }
        model.bar.onOpen = { [weak self] in self?.showWindow() }
        model.start()
        if !launchedAtLogin && !LaunchContext.isLoginItem(NSAppleEventManager.shared().currentAppleEvent) {
            showWindow()
        }
    }

    private func installMainMenu() {
        let menu = ApplicationMenu.build(appName: BrandAssets.applicationName,
                                         settingsTarget: self, settingsAction: #selector(showWindow))
        NSApp.mainMenu = menu
        NSApp.windowsMenu = menu.items.last?.submenu
    }

    private func languageDidChange() {
        installMainMenu()
        window?.title = L10n.t("TuckBar · 收纳栏")
        model.bar.refreshLanguage()
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    @objc func showWindow() {
        if window == nil {
            let view = LayoutView(model: model)
            let created = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            created.title = L10n.t("TuckBar · 收纳栏")
            created.contentView = NSHostingView(rootView: view)
            created.minSize = NSSize(width: 880, height: 580)
            created.isReleasedWhenClosed = false
            created.delegate = self
            created.center()
            window = created
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        // Opening settings should not preselect a control for keyboard input.
        // Tab can still enter the normal key-view loop when requested.
        window?.makeFirstResponder(nil)
        model.beginEditing()
    }

    private func hideEditor() {
        model.spacing.endAdjustmentBatch()
        window?.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !model.isMoving else { return false }
        model.endEditing()
        hideEditor()
        return false
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        model.updateEnvironment()
        Task { await model.refresh() }
    }
    func applicationDidResignActive(_ notification: Notification) { model.pausePreview() }
    func windowDidMiniaturize(_ notification: Notification) {
        model.spacing.endAdjustmentBatch()
        model.endEditing()
    }
    func windowDidDeminiaturize(_ notification: Notification) { model.beginEditing() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.isMoving && !model.restartingSelf ? .terminateCancel : .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
}

if CommandLine.arguments.contains("--spacing-relaunch-helper") {
    SpacingSelfRelaunch.runHelper()
} else if CommandLine.arguments.contains("--self-check") {
    Task { @MainActor in
        await SelfCheck.run()
        exit(0)
    }
    RunLoop.main.run()
} else if CommandLine.arguments.contains("--diagnose") {
    Diagnostics.run()
} else if CommandLine.arguments.contains("--diagnose-menu-items") {
    Task { @MainActor in
        guard AXIsProcessTrusted() else {
            print("Accessibility permission is not granted; no prompt was requested.")
            exit(1)
        }
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier != "local.tuckbar.preview"
        }.map { AppDescriptor(pid: $0.processIdentifier, name: $0.localizedName ?? "", bundleID: $0.bundleIdentifier ?? "") }
        let result = await AccessibilityReader().scan(apps: apps)
        for item in LayoutRules.ordered(result.items) {
            print("id=\(item.id) bundle=\(item.bundleID) ax=\(item.axIdentifier ?? "") frame=\(item.frame) window=\(item.window?.id ?? 0) native=\(item.window?.title ?? "")")
        }
        exit(0)
    }
    RunLoop.main.run()
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
