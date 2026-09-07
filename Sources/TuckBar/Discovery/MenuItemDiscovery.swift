import AppKit

enum MenuItemDiscovery {
    /// AX may briefly disappear during a native drag while the same WindowServer
    /// window is still present. A window-only fallback is not a new menu item.
    static func preservingIdentities(_ fresh: [MenuItem], known: [MenuItem]) -> [MenuItem] {
        let oldByWindow = Dictionary(grouping: known.filter { $0.window != nil }, by: { $0.window!.id })
        let newCounts = Dictionary(grouping: fresh.compactMap { $0.window?.id }, by: { $0 }).mapValues(\.count)
        let oldIDCounts = Dictionary(grouping: known, by: \.id).mapValues(\.count)
        return fresh.map { item in
            guard let window = item.window, newCounts[window.id] == 1,
                  let matches = oldByWindow[window.id], matches.count == 1,
                  let old = matches.first, oldIDCounts[old.id] == 1, let previous = old.window,
                  !fresh.contains(where: { $0.id == old.id && $0.window?.id != window.id }),
                  previous.ownerPID == window.ownerPID, previous.ownerBundleID == window.ownerBundleID,
                  previous.title == window.title, abs(previous.frame.midY - window.frame.midY) < 4,
                  item.bundleID.isEmpty || (item.bundleID == old.bundleID && item.pid == old.pid) else { return item }
            var restored = old
            restored.frame = item.frame; restored.window = window
            return restored
        }
    }

    /// Control Center retains inactive display replicas after switching screens.
    /// Exclude one only when a source-app AX record identifies its real window
    /// on the same bar. Offscreen collected items without that evidence remain.
    static func removingInactiveReplicas(_ windows: [ItemWindow], items: [MenuItem]) -> [ItemWindow] {
        windows.filter { candidate in
            guard !candidate.isOnScreen, candidate.ownerBundleID == "com.apple.controlcenter" else { return true }
            let sources = items.filter { item in
                guard let real = item.window else { return false }
                return candidate.isInactiveReplica(of: real, item: item)
            }
            return sources.count != 1
        }
    }

    static func merge(_ items: [MenuItem], windows: [ItemWindow]) -> [MenuItem] {
        let windows = removingInactiveReplicas(windows, items: items)
        let counts = Dictionary(grouping: items, by: \.id).mapValues(\.count)
        let matchedIDs = Set(items.compactMap { $0.window?.id })
        let eligible = items.filter { item in
            guard counts[item.id] == 1, item.bundleID != "local.tuckbar.preview",
                  item.window?.isTuckBarControl != true else { return false }
            // A stale AX extra can overlap a real item's window after it has been
            // removed from the bar. Do not turn that collision into a second icon.
            if item.window == nil {
                return !windows.contains { window in
                    let overlap = window.frame.intersection(item.frame)
                    return (window.ownerPID == item.pid || window.ownerBundleID == "com.apple.controlcenter") &&
                        !overlap.isNull && overlap.width * overlap.height > item.frame.width * item.frame.height / 2
                }
            }
            return true
        }
        // macOS can expose one window through both the source app and its host.
        // Preserve the source app's identity rather than showing the host alias too.
        func priority(_ item: MenuItem) -> Int {
            if let window = item.window, item.pid != window.ownerPID, !item.bundleID.isEmpty { return 0 }
            return item.axIdentifier == nil ? 2 : 1
        }
        var seenWindows = Set<CGWindowID>()
        var result = eligible.sorted {
            priority($0) == priority($1) ? $0.id < $1.id : priority($0) < priority($1)
        }.filter { item in
            guard let window = item.window else { return true }
            return seenWindows.insert(window.id).inserted
        }
        for window in windows where !matchedIDs.contains(window.id) && !window.isTuckBarControl &&
            !window.title.isEmpty && window.title != "DragPlaceholder" && window.frame.width <= 512 &&
            window.layer == Int(CGWindowLevelForKey(.statusWindow)) &&
            ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.screencaptureui"].contains(window.ownerBundleID) {
            let item = MenuItem(id: "window:\(window.id)", pid: window.ownerPID, bundleID: "", appName: "菜单栏组件",
                                title: window.title, frame: window.frame, window: window)
            // Keep genuine window-only extras, but never guess between coincident windows.
            if ItemWindow.match(item, in: windows)?.id == window.id { result.append(item) }
        }
        return LayoutRules.ordered(result)
    }
}
