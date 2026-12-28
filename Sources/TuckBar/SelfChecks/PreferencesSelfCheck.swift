import AppKit

enum PreferencesSelfCheck {
    @MainActor static func run() -> Int {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            guard condition() else { fputs("FAIL: \(name)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(name)")
        }

        // 界面语言解析：跟随系统使用首选语言，不支持的语言回退英文。
        check(InterfaceLanguage.resolved(selection: .system, preferred: ["zh-Hans-CN"]) == .simplifiedChinese,
              "跟随系统在中文环境选择简体中文")
        check(InterfaceLanguage.resolved(selection: .system, preferred: ["en-US"]) == .english,
              "跟随系统在英文环境选择英文")
        check(InterfaceLanguage.resolved(selection: .system, preferred: ["ja-JP"]) == .english,
              "跟随系统对未支持语言回退英文")
        check(InterfaceLanguage.resolved(selection: .system, preferred: []) == .english,
              "缺少系统语言时回退英文")
        check(InterfaceLanguage.resolved(selection: .english, preferred: ["zh-Hans-CN"]) == .english &&
              InterfaceLanguage.resolved(selection: .simplifiedChinese, preferred: ["en-US"]) == .simplifiedChinese,
              "手动选择优先于系统语言")
        let suiteName = "local.tuckbar.preview.selfcheck.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        check(InterfaceLanguage.stored(in: defaults) == .system && AppearanceMode.stored(in: defaults) == .system,
              "未保存选择时默认跟随系统")
        defaults.set(InterfaceLanguage.english.rawValue, forKey: PreferencesKeys.interfaceLanguage)
        defaults.set(AppearanceMode.dark.rawValue, forKey: PreferencesKeys.appearanceMode)
        check(InterfaceLanguage.stored(in: defaults) == .english && AppearanceMode.stored(in: defaults) == .dark,
              "语言与外观选择可持久保存并读取")
        defaults.set("unsupported", forKey: PreferencesKeys.interfaceLanguage)
        check(InterfaceLanguage.stored(in: defaults) == .system, "无法识别的语言值回退跟随系统")

        // 立即生效的文案切换与回退。
        L10n.configure(selection: .simplifiedChinese, preferred: [])
        check(L10n.t("设置…") == "设置…" && L10n.t("间距 %@", "6") == "间距 6",
              "中文界面保留原文与参数替换")
        let fallback = L10n.t("未收录的自检文案")
        check(fallback == "未收录的自检文案", "未收录的文案回退中文原文")
        L10n.configure(selection: .english, preferred: [])
        check(L10n.t("设置…") == "Settings…" && L10n.t("间距 %@", "6") == "Spacing 6",
              "英文界面即时切换并完成参数替换")
        check(L10n.t("%@，%@", "a", "b") == "a, b" && L10n.t("、") == ", ",
              "英文参数连接符适配")
        check(InterfaceLanguage.system.title == "Follow System" && AppearanceMode.light.title == "Light",
              "设置项标题随界面语言本地化")
        check(L10n.english.values.allSatisfy { !$0.isEmpty }, "英文文案表不含空值")
        let duplicateCheck = L10n.english.keys.contains(L10n.t("设置…")) == false
        check(duplicateCheck, "切换后的文案不作为新的查找键")
        L10n.configure(selection: .simplifiedChinese, preferred: [])

        // 外观模式映射。
        check(AppearanceMode.system.appearance == nil, "外观跟随系统时不强制外观")
        check(AppearanceMode.light.appearance?.name == .aqua, "浅色模式使用 Aqua 外观")
        check(AppearanceMode.dark.appearance?.name == .darkAqua, "深色模式使用 Dark Aqua 外观")
        check(AppearanceMode.allCases.map(\.title) == ["跟随系统", "浅色", "深色"], "外观选项覆盖跟随系统、浅色与深色")

        // 版本信息来自应用元数据；未打包运行时说明为开发构建。
        check(BuildInfo.display(version: "0.1.0", build: "20") == "0.1.0 (20)", "版本信息同时展示产品版本与构建号")
        check(BuildInfo.display(version: "0.1.0", build: nil) == "0.1.0", "缺少构建号时只展示产品版本")
        check(BuildInfo.display(version: nil, build: "1") == L10n.t("开发构建"), "缺少应用元数据时展示开发构建")
        check(BuildInfo.display(version: "", build: "") == L10n.t("开发构建"), "空版本值不冒充正式版本")

        // 标准主菜单快捷键与语言重建。
        let target = NSObject()
        let action = Selector(("selfCheckSettings"))
        let menu = ApplicationMenu.build(appName: "TuckBar", settingsTarget: target, settingsAction: action)
        func item(_ menu: NSMenu, key: String, modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem? {
            menu.items.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
        }
        check(menu.items.count == 4 && menu.items.map(\.title) == ["TuckBar", "文件", "编辑", "窗口"],
              "主菜单包含应用、文件、编辑与窗口四个标准菜单")
        let appMenu = menu.items[0].submenu!
        check(item(appMenu, key: ",")?.title == "设置…" && item(appMenu, key: ",")?.target === target &&
              item(appMenu, key: ",")?.action == action, "⌘, 打开同一个设置窗口")
        check(item(appMenu, key: "h")?.action == #selector(NSApplication.hide(_:)), "⌘H 隐藏应用")
        check(item(appMenu, key: "q")?.action == #selector(NSApplication.terminate(_:)), "⌘Q 退出应用")
        check(item(menu.items[1].submenu!, key: "w")?.action == #selector(NSWindow.performClose(_:)), "⌘W 关闭窗口")
        check(item(menu.items[3].submenu!, key: "m")?.action == #selector(NSWindow.performMiniaturize(_:)), "⌘M 最小化窗口")
        let editMenu = menu.items[2].submenu!
        check(item(editMenu, key: "x")?.action == #selector(NSText.cut(_:)) &&
              item(editMenu, key: "c")?.action == #selector(NSText.copy(_:)) &&
              item(editMenu, key: "v")?.action == #selector(NSText.paste(_:)) &&
              item(editMenu, key: "a")?.action == #selector(NSText.selectAll(_:)),
              "编辑菜单提供剪切、复制、粘贴与全选")
        check(item(editMenu, key: "z")?.action == Selector(("undo:")) &&
              item(editMenu, key: "z", modifiers: [.command, .shift])?.action == Selector(("redo:")),
              "编辑菜单提供撤销与重做")
        L10n.configure(selection: .english, preferred: [])
        let englishMenu = ApplicationMenu.build(appName: "TuckBar", settingsTarget: target, settingsAction: action)
        check(englishMenu.items.map(\.title) == ["TuckBar", "File", "Edit", "Window"] &&
              item(englishMenu.items[0].submenu!, key: ",")?.title == "Settings…",
              "切换语言后重建的主菜单使用本地化标题")
        L10n.configure(selection: .simplifiedChinese, preferred: [])
        return passed
    }
}
