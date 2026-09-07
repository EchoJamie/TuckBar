import AppKit

/// macOS 26 keeps source-side status windows above an inactive display and
/// draws a Control Center host on the active bar. Resolve our own controls
/// as a pair before choosing a display; never choose by old AppKit coordinates.
enum StatusItemHosting {
    static func resolve(windows: [ItemWindow], toggleLength: CGFloat, dividerLength: CGFloat,
                        previousDivider: ItemWindow? = nil, alwaysDividerLength: CGFloat? = nil,
                        previousAlwaysDivider: ItemWindow? = nil) -> [String: ItemWindow] {
        let own = windows.filter(\.isTuckBarControl)
        func unique(_ candidates: [ItemWindow], named name: String) -> ItemWindow? {
            // When multiple displays draw menu bars, the named original is the
            // one exposed by AX. Use a proxy only while that original is inactive.
            let named = candidates.filter { $0.title == name }
            if named.count == 1 { return named[0] }
            let hosted = candidates.filter { $0.ownerBundleID == "com.apple.controlcenter" && $0.title == "local.tuckbar.preview" }
            if hosted.count == 1 { return hosted[0] }
            return candidates.count == 1 ? candidates[0] : nil
        }
        func fits(_ window: ItemWindow, _ length: CGFloat) -> Bool {
            window.frame.width >= length && window.frame.width <= length + 12
        }
        guard let toggle = unique(own.filter { $0.isOnScreen && fits($0, toggleLength) && $0.title != "TuckBar.Divider" && $0.title != "TuckBar.AlwaysHidden" }, named: "TuckBar.Toggle") else { return [:] }
        let sameBar = own.filter { $0.id != toggle.id && abs($0.frame.midY - toggle.frame.midY) < 4 }
        var divider: ItemWindow?
        if let previousDivider, let current = sameBar.first(where: {
            $0.id == previousDivider.id && $0.ownerPID == previousDivider.ownerPID && $0.title == previousDivider.title
        }) {
            // Width can still be between its old and new values during layout.
            divider = current
        } else {
            divider = unique(sameBar.filter { fits($0, dividerLength) && $0.title != "TuckBar.Toggle" && $0.title != "TuckBar.AlwaysHidden" && $0.id != previousAlwaysDivider?.id }, named: "TuckBar.Divider")
        }
        var always: ItemWindow?
        if let length = alwaysDividerLength {
            let remaining = sameBar.filter { $0.id != divider?.id && $0.title != "TuckBar.Divider" }
            if let previousAlwaysDivider, let current = remaining.first(where: {
                $0.id == previousAlwaysDivider.id && $0.ownerPID == previousAlwaysDivider.ownerPID && $0.title == previousAlwaysDivider.title
            }) { always = current }
            else { always = unique(remaining.filter { fits($0, length) }, named: "TuckBar.AlwaysHidden") }
            // Anonymous Control Center hosts have no separate identifiers. The
            // native section invariant puts the always-hidden boundary first.
            if divider == nil && always == nil {
                let proxies = sameBar.filter { $0.ownerBundleID == "com.apple.controlcenter" && $0.title == "local.tuckbar.preview" }
                    .sorted { $0.frame.minX < $1.frame.minX }
                if proxies.count == 2, fits(proxies[0], length), fits(proxies[1], dividerLength) {
                    always = proxies[0]; divider = proxies[1]
                }
            }
        }
        var result = [MenuGroups.toggleID: toggle]
        if let always { result[MenuGroups.alwaysDividerID] = always }
        if let divider { result[MenuGroups.dividerID] = divider }
        return result
    }
}
