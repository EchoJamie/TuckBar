import AppKit
import Foundation

enum PreferencesKeys {
    static let interfaceLanguage = "interfaceLanguage"
    static let appearanceMode = "appearanceMode"
}

extension Notification.Name {
    static let interfaceLanguageDidChange = Notification.Name("TuckBar.interfaceLanguageDidChange")
}

enum InterfaceLanguage: String, CaseIterable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    /// Menu label; each language uses its own name, while system is translated.
    var title: String {
        switch self {
        case .system: return L10n.t("跟随系统")
        case .simplifiedChinese: return "简体中文"
        case .english: return "English"
        }
    }

    /// `system` follows the first preferred language; unsupported languages use English.
    static func resolved(selection: InterfaceLanguage, preferred: [String] = Locale.preferredLanguages) -> InterfaceLanguage {
        switch selection {
        case .system: return preferred.first?.hasPrefix("zh") == true ? .simplifiedChinese : .english
        case .simplifiedChinese, .english: return selection
        }
    }

    static func stored(in defaults: UserDefaults = .standard) -> InterfaceLanguage {
        InterfaceLanguage(rawValue: defaults.string(forKey: PreferencesKeys.interfaceLanguage) ?? "") ?? .system
    }
}

enum AppearanceMode: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return L10n.t("跟随系统")
        case .light: return L10n.t("浅色")
        case .dark: return L10n.t("深色")
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    static func stored(in defaults: UserDefaults = .standard) -> AppearanceMode {
        AppearanceMode(rawValue: defaults.string(forKey: PreferencesKeys.appearanceMode) ?? "") ?? .system
    }
}

/// In-code string catalog: the Chinese copy in source is the lookup key, and
/// switching language updates the interface without relaunching the app.
enum L10n {
    nonisolated(unsafe) static var resolved: InterfaceLanguage = .simplifiedChinese

    static func configure(selection: InterfaceLanguage, preferred: [String] = Locale.preferredLanguages) {
        resolved = InterfaceLanguage.resolved(selection: selection, preferred: preferred)
    }

    static func t(_ source: String, _ arguments: CVarArg...) -> String {
        let format = resolved == .english ? (english[source] ?? source) : source
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: Locale.current, arguments: arguments)
    }

    static let english: [String: String] = [
        // 通用设置
        "跟随系统": "Follow System",
        "浅色": "Light",
        "深色": "Dark",
        "界面": "Interface",
        "界面语言": "Language",
        "界面语言即时生效，选择会保留。": "Language changes apply immediately and are remembered.",
        "外观": "Appearance",
        "启动": "Startup",
        "登录时启动 TuckBar": "Launch TuckBar at login",
        "开机登录后自动驻留菜单栏，不弹出设置窗口。": "After login, stays in the menu bar without opening the settings window.",
        "打开系统登录项设置": "Open Login Items Settings",
        "版本": "Version",
        "开发构建": "Development Build",

        // 页面与流程
        "图标整理": "Arrange Icons",
        "图标间距": "Icon Spacing",
        "通用": "General",
        "授予权限": "Grant Permissions",
        "检查冲突": "Check Conflicts",
        "整理图标": "Arrange Icons",

        // 登录项
        "已开启，下次登录时自动启动。": "On. Starts automatically at next login.",
        "未开启。": "Off.",
        "等待系统批准，请在系统设置的登录项中允许 TuckBar。": "Waiting for approval. Allow TuckBar in Login Items in System Settings.",
        "尚无可用的登录项，开启后将向系统注册。": "No login item exists yet. Turning it on registers it with the system.",
        "暂时无法确认登录项状态。": "Unable to determine the login item status.",
        "无法开启登录时启动：%@": "Could not enable launch at login: %@",
        "无法关闭登录时启动：%@": "Could not disable launch at login: %@",

        // 应用菜单
        "设置…": "Settings…",
        "关于 %@": "About %@",
        "隐藏 %@": "Hide %@",
        "隐藏其他": "Hide Others",
        "显示全部": "Show All",
        "退出 TuckBar": "Quit TuckBar",
        "TuckBar · 收纳栏": "TuckBar",
        "文件": "File",
        "关闭窗口": "Close Window",
        "编辑": "Edit",
        "撤销": "Undo",
        "重做": "Redo",
        "剪切": "Cut",
        "复制": "Copy",
        "粘贴": "Paste",
        "全选": "Select All",
        "窗口": "Window",
        "最小化": "Minimize",
        "缩放": "Zoom",
        "前置全部窗口": "Bring All to Front",

        // 主模型
        "其他菜单栏管理器": "Other menu bar manager",
        "在常驻和收起栏之间拖动图标；同一栏内拖动调整顺序。": "Drag icons between the always-visible and collapsed sections; drag within a section to reorder.",
        "部分图标实际跨区，已保留该区域的显示状态，可继续整理。": "Some icons are physically in another section. Its visibility was kept; you can keep arranging.",
        "正在恢复收纳区域…": "Restoring the collection area…",
        "分组排列已就绪。": "Group layout is ready.",
        "恢复已取消，菜单栏保持展开，可手动重试。": "Restore cancelled. The menu bar stays expanded; you can try again manually.",
        "%@ 菜单栏保持展开，请手动重试恢复。": "%@ The menu bar stays expanded; try restoring again manually.",
        "应用": "App",
        "预览未更新：%@ 图标记录已保留，可继续整理或稍后刷新。": "Preview not updated: %@ Icon records were kept; keep arranging or refresh later.",
        "原分组已保留，部分图标实际位置不一致，可主动整理。": "Saved groups were kept; some icons differ from their recorded positions. You can arrange manually.",
        "已核对图标分组与原生位置。": "Icon groups match their native positions.",
        "当前无法整理，请等待操作完成或刷新后重试。": "Arranging is unavailable right now. Wait for the current operation or refresh and try again.",
        "图标已经在这个位置，或目标已变化。": "The icon is already here or the target changed.",
        "正在调整分组，其他图标的归属保持不变…": "Adjusting groups. Other icons keep their membership…",
        "这个组件不能收起，只能放在常驻栏。": "This component cannot be hidden; it can only stay in the always-visible section.",
        "本次图标已调整，其他位置差异保留，可继续整理。": "The icon was moved. Other position differences remain; you can keep arranging.",
        "已调整图标，并读取实际位置。": "Icon moved and actual position verified.",
        "调整已取消，原分组记录保留，可继续整理。": "Adjustment cancelled. Saved groups were kept; you can keep arranging.",
        "%@ 原分组记录保留，可继续整理。": "%@ Saved groups were kept; you can keep arranging.",
        "尚未识别到可刷新的菜单栏应用，请重新读取后再试。": "No menu bar applications to refresh were found. Reload and try again.",
        "无法保存图标分组恢复状态，尚未重开应用。": "Could not save icon group recovery state. Applications were not reopened.",
        "已停止后续刷新，未完成的应用可稍后重试。": "Further refreshes stopped. You can retry unfinished applications later.",

        // 排列与拖动
        "整理期间图标已变化，本次调整已停止，请刷新后重试。": "Icons changed during arrangement. This adjustment stopped; refresh and try again.",
        "图标分组与菜单栏实际位置不一致。": "Icon groups do not match the actual menu bar positions.",
        "目标排列需要移动 macOS 固定组件，本次调整已停止。": "The target layout requires moving a macOS-fixed component. This adjustment stopped.",
        "系统未完成收纳区域调整，已停止并保留实际位置。": "The system did not finish adjusting the collection area. Stopped and kept the actual positions.",
        "菜单栏图标尚未完整读取，本次操作已停止，请刷新后重试。": "The menu bar icons were not fully read. This operation stopped; refresh and try again.",
        "请先在系统设置中允许 TuckBar 使用辅助功能。": "Allow TuckBar to use Accessibility in System Settings first.",
        "请松开鼠标和修饰键后重试。": "Release the mouse button and modifier keys, then try again.",
        "无法创建菜单栏拖动事件。": "Could not create the menu bar drag event.",
        "检测到鼠标移动，已停止调整。请重试。": "Mouse movement detected. Adjustment stopped; try again.",
        "图标窗口已变化，请刷新后重试。": "The icon window changed. Refresh and try again.",
        "macOS 未接收图标移动事件，请刷新后重试。": "macOS did not accept the icon move event. Refresh and try again.",
        "macOS 尚未提起图标，已停止移动，请重试。": "macOS did not pick up the icon in time. Moving stopped; try again.",

        // 品牌与发现
        "TuckBar 收纳栏": "TuckBar menu bar tray",
        "展开收起的图标": "Expand tucked icons",
        "收起图标": "Tuck Icons",
        "菜单栏组件": "Menu Bar Item",

        // 编辑区
        " · 当前图像不可用": " · Image unavailable",
        " · 上次读取的图像": " · Last captured image",
        "将无需日常展开的图标拖到这里": "Drag icons you don't need every day here",
        "将图标拖到这里": "Drag icons here",
        "移到%@": "Move to %@",
        "向左移动": "Move Left",
        "向右移动": "Move Right",
        "显示": "Visible",
        "收纳": "Hidden",
        "完全隐藏": "Always Hidden",

        // 设置界面
        "刷新": "Refresh",
        "正在调整图标…": "Adjusting icons…",
        "停止调整": "Stop Adjusting",
        "先允许收纳栏显示和整理图标": "First allow TuckBar to show and arrange icons",
        "辅助功能已开启": "Accessibility is on",
        "辅助功能：用于拖动和调整图标": "Accessibility: for dragging and arranging icons",
        "屏幕录制权限已开启": "Screen Recording is on",
        "屏幕录制：用于显示菜单栏实际图像": "Screen Recording: for showing actual menu bar images",
        "预览只读取菜单栏区域，不录制音频、不保存截图。授权后返回这里，收纳栏会自动继续。": "Previews read only the menu bar area; no audio is recorded and no screenshots are saved. Return here after granting permission and TuckBar continues automatically.",
        "开启辅助功能权限": "Enable Accessibility",
        "在系统设置 → 隐私与安全性 → 辅助功能中，打开 %@。": "In System Settings → Privacy & Security → Accessibility, turn on %@.",
        "开启屏幕录制权限": "Enable Screen Recording",
        "在系统设置的屏幕录制权限页允许 %@。如系统要求重新打开应用，请按系统提示操作。": "Allow %@ in Screen Recording in System Settings. If the system asks you to reopen the app, follow the system prompt.",
        "两项权限就绪后再检查其他菜单栏管理器。": "Both permissions are checked before looking for other menu bar managers.",
        "所需权限已开启": "Required permissions are on",
        "先退出其他菜单栏管理器": "First quit other menu bar managers",
        "同时管理菜单栏会互相影响图标位置。请从以下应用的菜单中选择退出：": "Managing the menu bar at the same time affects icon positions. Quit them from their own menus:",
        "退出后自动继续，进入图标整理。": "Continues automatically after you quit them and opens icon arrangement.",
        "重新检查": "Check Again",
        "收纳已暂停": "TuckBar is paused",
        "权限和运行环境已就绪。恢复后，可以继续整理和收起菜单栏图标。": "Permissions and environment are ready. Resume to arrange and tuck menu bar icons again.",
        "恢复收纳": "Resume TuckBar",
        "展开与收起": "Expand and Collapse",
        "点击 TuckBar 图标切换": "Click the TuckBar icon to toggle",
        "在菜单栏上下滑动切换": "Scroll on the menu bar to toggle",
        "两种方式可独立开启，滑动方向跟随系统滚动设置。右键菜单始终可用。": "Both options work independently. Scroll direction follows the system setting. The context menu is always available.",
        "展开后 10 秒自动收起": "Collapse 10 seconds after expanding",
        "正在刷新间距…": "Refreshing spacing…",
        "停止后续刷新": "Stop Refreshing",
        "已完成": "completed",
        "当前步骤": "current step",
        "待完成": "upcoming",
        "%@，%@": "%@, %@",
        "、": ", ",

        // 整理界面
        "拖动图标，整理菜单栏": "Drag icons to arrange the menu bar",
        "拖动时空位跟随位置，松手后应用。拖到区域外或按 Esc 取消。TuckBar 可在显示区排序，收纳组在它左侧展开。": "While dragging, the gap follows the pointer and applies on release. Drop outside the sections or press Esc to cancel. TuckBar can be reordered in the visible section; the hidden group expands to its left.",
        "正在调整收纳区域，分组归属已保留。": "Adjusting the collection area; group membership was kept.",
        "分组记录已保留；可主动整理或重试。": "Group records were kept; arrange manually or retry.",
        "恢复收纳区域": "Restore Collection Area",
        "始终显示 · TuckBar 也可排序": "Always visible · TuckBar can also be reordered",
        "点击 TuckBar 展开": "Click TuckBar to expand",
        "在菜单栏滑动展开": "Scroll on the menu bar to expand",
        "通过右键菜单展开": "Expand from the context menu",
        "普通展开仍隐藏 · 整理时可移回": "Stays hidden on normal expand · Move back while arranging",
        "当前菜单栏预览": "Current menu bar preview",
        "部分图像为上次读取的缓存，非当前画面；图标记录保留，可继续整理。": "Some images are cached from the last read, not the current screen. Icon records were kept; you can keep arranging.",
        "请先开启屏幕录制权限，以显示菜单栏的实际图标。": "Enable Screen Recording to show the actual menu bar icons.",
        "当前显示器已变化，请重新刷新预览。": "The display changed. Refresh the preview.",
        "菜单栏暂时不可见。请退出全屏或显示菜单栏后再刷新。": "The menu bar is not visible. Exit full screen or show the menu bar, then refresh.",
        "屏幕捕获服务未及时响应。": "Screen capture did not respond in time.",
        "图标已经在这个位置。": "The icon is already in this position.",
        "macOS 固定了这个组件的位置，无法移动。": "macOS fixes this component's position; it cannot be moved.",
        "请把两个图标放在同一块屏幕的菜单栏后再调整。": "Place both icons on the same display's menu bar before arranging.",
        "未能确认图标窗口，请刷新后重试。": "Could not confirm the icon window. Refresh and try again.",
        "图标位于屏幕范围外。请先展开菜单栏，或暂时减少菜单栏图标后重试。": "The icon is outside the screen. Expand the menu bar or temporarily reduce menu bar icons, then try again.",

        // 状态栏
        "收纳栏": "TuckBar Tray",
        "收起区域边界": "Collection boundary",
        "完全隐藏区域边界": "Always-hidden boundary",
        "收纳栏：展开图标": "TuckBar tray: expand icons",
        "收纳栏：收起图标": "TuckBar tray: tuck icons",
        "点击展开图标；右键整理": "Click to expand icons; right-click to arrange",
        "点击收起图标；右键整理": "Click to tuck icons; right-click to arrange",
        "右键整理图标": "Right-click to arrange icons",
        "展开图标": "Expand Icons",
        "暂停收纳": "Pause TuckBar",

        // 间距
        "系统设置": "System",
        "沿用系统": "System default",
        "间距 %@": "Spacing %@",
        "间距 %@，留白 %@": "Spacing %@, padding %@",
        "紧凑": "Compact",
        "适中": "Balanced",
        "宽松": "Spacious",
        "自定义": "Custom",
        "请选择 0 到 12 之间的间距。": "Choose a spacing between 0 and 12.",
        "无法读取当前间距设置。请重新读取后再试。": "Could not read the current spacing. Reload and try again.",
        "无法保存或读取本轮调整前的恢复记录。": "Could not save or read the restore point for this round.",
        "间距已被其他工具修改。请重新读取，再确认要应用的设置。": "Spacing was changed by another tool. Reload and confirm the values to apply.",
        "设置未能保存，已恢复本次操作前的值。": "Settings were not saved; values were restored to before this operation.",
        "设置保存失败，且未能完整恢复。本轮起点仍已保留，请重新读取后使用“恢复本轮调整前”。": "Saving failed and the previous values could not be fully restored. The restore point is still kept; reload and use “Restore Before This Round”.",
        "尚未读取": "Not loaded yet",
        "沿用系统设置": "Using system setting",
        "自定义 · %@": "Custom · %@",
        "本轮首次应用新间距时记录起点；离开此页或关闭设置窗口即结束本轮。": "The restore point is recorded on the first apply in this round. Leaving this page or closing the settings window ends the round.",
        "本轮起点：%@ · %@。本轮内多次应用不覆盖；离开此页或关闭设置窗口即结束本轮。": "Restore point: %@ · %@. Later applies in this round keep it. Leaving this page or closing the settings window ends the round.",
        "恢复本轮调整前": "Restore Before This Round",
        "设置已保存，正在准备刷新菜单栏应用。": "Settings saved. Preparing to refresh menu bar applications.",
        "准备重新打开相关应用…": "Preparing to reopen related applications…",
        "正在重新加载 Control Center…": "Reloading Control Center…",
        "正在重新打开 %@…": "Reopening %@…",
        "正在重新打开 TuckBar…": "Reopening TuckBar…",
        "间距设置已在其他位置变化。请重新选择要应用的设置。": "Spacing changed elsewhere. Choose the settings to apply again.",
        "菜单栏应用已刷新，请查看当前菜单栏的实际间距。": "Menu bar applications were refreshed. Check the actual spacing in the menu bar.",
        "设置已保存，%@ 尚待刷新。": "Settings saved. Waiting to refresh: %@.",
        "无法保存应用刷新进度。": "Could not save the application refresh progress.",
        "TuckBar 将在最后重新打开。": "TuckBar will reopen last.",
        "应用位置已变化，请重新读取应用列表。": "The application location changed. Reload the application list.",
        "存在多个应用实例，请手动重新打开。": "Multiple application instances are running. Reopen it manually.",
        "新的应用实例尚未完成启动，请稍后重试。": "The new instance has not finished launching. Try again shortly.",
        "应用未接受退出请求，已保留运行。": "The application did not accept the quit request and is still running.",
        "应用尚未退出，请处理它的保存提示后重试。": "The application has not quit. Resolve its save prompt and try again.",
        "尚未确认 Control Center 重新加载，请稍后重试。": "Control Center reload is not confirmed yet. Try again shortly.",
        "应用路径已变化，请手动重新打开。": "The application path changed. Reopen it manually.",
        "应用尚未完成启动，请手动检查后重试。": "The application has not finished launching. Check it manually and try again.",
        "无法找到 TuckBar 可执行文件。": "Could not locate the TuckBar executable.",
        "当前菜单栏": "Current Menu Bar",
        "新间距待应用": "New spacing pending",
        "正在重新打开应用，画面暂时保留；完成后重新读取。": "Reopening applications; the image is kept temporarily and reloads afterwards.",
        "保持实际图标、原始大小和当前间距，应用后刷新真实结果。": "Shows actual icons at original size with current spacing; apply to refresh the real result.",
        "正在重新加载菜单栏，完成后更新预览。": "Reloading the menu bar; the preview updates when done.",
        "正在读取当前菜单栏…": "Reading the current menu bar…",
        "间距设置": "Spacing Settings",
        "已保存：%@": "Saved: %@",
        "间距": "Spacing",
        "已保存的旧间距为 %@，新范围为 0～12。": "Saved legacy spacing is %@; the new range is 0–12.",
        "从 12 开始调整": "Start from 12",
        "自定义间距": "Custom spacing",
        "由 macOS 决定间距，没有固定数值。": "macOS decides the spacing; there is no fixed value.",
        "点击“应用并刷新”后保存间距，并自动重新打开菜单栏应用，包括 Control Center 和 TuckBar。应用的保存提示会保留；当前数值也可再次应用。": "Click “Apply and Refresh” to save the spacing and automatically reopen menu bar applications, including Control Center and TuckBar. Save prompts in applications are preserved; current values can be applied again.",
        "应用并刷新": "Apply and Refresh",
        "重新读取": "Reload",
        "无法确认所属应用：%@，可自行重新打开。": "Could not identify the owning applications: %@. You can reopen them manually.",
        "仅重试待刷新应用": "Retry Pending Applications",
        "待刷新": "Pending",
    ]
}

enum BuildInfo {
    static var version: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }
    static var build: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String }
    static var displayText: String { display(version: version, build: build) }

    /// Product version comes from app metadata; unbundled `swift run` has none.
    static func display(version: String?, build: String?) -> String {
        guard let version, !version.isEmpty else { return L10n.t("开发构建") }
        guard let build, !build.isEmpty else { return version }
        return "\(version) (\(build))"
    }
}
