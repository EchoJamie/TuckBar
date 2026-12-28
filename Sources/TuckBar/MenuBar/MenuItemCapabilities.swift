import Foundation

struct MenuItemCapabilities: Equatable {
    let canMove: Bool
    let canHide: Bool
}

/// Component identity is separate from display text and from the process hosting its window.
/// Compatibility rules are based on the system components, never a blanket Apple-app restriction.
enum SystemComponentPolicy {
    struct Identity: Equatable {
        let namespace: String
        let component: String
    }

    static func identity(for item: MenuItem) -> Identity? {
        // A known source application wins over Control Center's hosting relationship on macOS 26.
        let namespace = (item.bundleID.isEmpty ? item.window?.ownerBundleID ?? "" : item.bundleID).lowercased()
        guard ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.screencaptureui"].contains(namespace) else { return nil }
        let genericNames: Set<String> = [namespace, "controlcenter", "control center", "控制中心", "systemuiserver", "system ui server"]
        func token(_ raw: String?) -> String? {
            guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !value.isEmpty, !genericNames.contains(value) else { return nil }
            // Control Center's numbered host windows do not identify a component.
            // Keep ScreenCaptureUI's Item-0 identity, which has a specific policy.
            if namespace == "com.apple.controlcenter", value.range(of: "^item-[0-9]+$", options: .regularExpression) != nil { return nil }
            for prefix in ["com.apple.controlcenter.", "com.apple.systemuiserver.", "com.apple.screencaptureui.", "com.apple.menuextra."] {
                if value.hasPrefix(prefix) { value = String(value.dropFirst(prefix.count)); break }
            }
            return value
        }
        // The native menu-window token is authoritative; AX is used when it is unavailable.
        // item.title can be a translated app-name fallback, so it must never decide capability.
        guard let component = token(item.window?.title) ?? token(item.axIdentifier) else { return nil }
        return Identity(namespace: namespace, component: component)
    }

    static func capabilities(for item: MenuItem, on version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> MenuItemCapabilities {
        guard item.frame.width > 0, item.frame.height > 0 else { return MenuItemCapabilities(canMove: false, canHide: false) }
        guard let identity = identity(for: item) else { return MenuItemCapabilities(canMove: true, canHide: true) }
        // Live Activities are transient system presentations, not persistent
        // application status items. Match the component type, not the vendor.
        if identity.namespace == "com.apple.controlcenter", identity.component.hasSuffix(".liveactivity") {
            return MenuItemCapabilities(canMove: false, canHide: false)
        }
        let current = (version.majorVersion, version.minorVersion, version.patchVersion)
        switch (identity.namespace, identity.component) {
        case ("com.apple.controlcenter", "clock"),
             ("com.apple.controlcenter", "bentobox"),
             ("com.apple.controlcenter", "bentobox-0"):
            // BentoBox-0 is the main button on macOS 26. Other BentoBox-N modules can move.
            return MenuItemCapabilities(canMove: false, canHide: false)
        case ("com.apple.systemuiserver", "siri") where current < (26, 0, 0):
            return MenuItemCapabilities(canMove: false, canHide: false)
        case ("com.apple.controlcenter", "audiovideomodule"),
             ("com.apple.controlcenter", "audiovideo"),
             ("com.apple.controlcenter", "facetime"),
             ("com.apple.screencaptureui", "item-0"):
            return MenuItemCapabilities(canMove: true, canHide: false)
        case ("com.apple.controlcenter", "musicrecognition") where current < (15, 3, 2):
            return MenuItemCapabilities(canMove: true, canHide: false)
        default:
            return MenuItemCapabilities(canMove: true, canHide: true)
        }
    }
}
