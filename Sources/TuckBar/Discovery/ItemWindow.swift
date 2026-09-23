import AppKit

/// An AX item keeps its application identity; on macOS 26 its window may belong to Control Center.
struct ItemWindow: Sendable, Equatable {
    let id: CGWindowID
    let ownerPID: pid_t
    let ownerBundleID: String
    let title: String
    let frame: CGRect
    let layer: Int
    var isOnScreen: Bool = true

    var isTuckBarControl: Bool {
        ownerBundleID == "local.tuckbar.preview" ||
        (ownerBundleID == "com.apple.controlcenter" &&
         ["local.tuckbar.preview", "TuckBar.Divider", "TuckBar.AlwaysHidden", "TuckBar.Toggle"].contains(title))
    }

    var hasMenuBarSize: Bool {
        frame.minX.isFinite && frame.minY.isFinite && frame.width.isFinite && frame.height.isFinite &&
            frame.width > 0 && frame.height > 0 && frame.height <= 64 &&
            (frame.width < 4096 || isTuckBarControl)
    }

    func hasSameIdentity(as other: ItemWindow) -> Bool {
        id == other.id && ownerPID == other.ownerPID && ownerBundleID == other.ownerBundleID &&
            title == other.title && abs(frame.midY - other.frame.midY) < 4
    }

    static func readMenuBar() -> [ItemWindow] {
        let windows = readAll()
        guard let active = NativeMenuWindows.activeIDs() else { return windows }
        return windows.filter { active.contains($0.id) && $0.title != "DragPlaceholder" }
    }

    /// AppKit's window number can be a sentinel or a host-side value outside CGWindowID's range.
    static func windowID(fromAppKitNumber number: Int) -> CGWindowID? {
        guard let id = CGWindowID(exactly: number), id != kCGNullWindowID else { return nil }
        return id
    }

    static func readAll(options: CGWindowListOption = .optionAll, relativeTo id: CGWindowID = kCGNullWindowID) -> [ItemWindow] {
        guard let rows = CGWindowListCopyWindowInfo(options, id) as? [[String: Any]] else { return [] }
        var bundles: [pid_t: String] = [:]
        return rows.compactMap { row in
            guard let id = row[kCGWindowNumber as String] as? UInt32,
                  let pid = row[kCGWindowOwnerPID as String] as? Int32,
                  let layer = row[kCGWindowLayer as String] as? Int,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  layer >= CGWindowLevelForKey(.mainMenuWindow), layer <= CGWindowLevelForKey(.statusWindow) + 1 else { return nil }
            let bundle = bundles[pid] ?? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
            bundles[pid] = bundle
            let window = ItemWindow(id: id, ownerPID: pid, ownerBundleID: bundle,
                              title: row[kCGWindowName as String] as? String ?? "", frame: frame, layer: layer,
                              isOnScreen: row[kCGWindowIsOnscreen as String] as? Bool ?? false)
            // The collapsed divider is intentionally wider than the display.
            // Keep its real host bounds, including system padding, for read-back.
            return window.hasMenuBarSize ? window : nil
        }
    }

    func isInactiveReplica(of real: ItemWindow, item: MenuItem) -> Bool {
        guard !isOnScreen, id != real.id, ownerBundleID == "com.apple.controlcenter",
              abs(frame.midY - real.frame.midY) < 4,
              abs(frame.width - real.frame.width) <= 2, abs(frame.height - real.frame.height) <= 2 else { return false }
        if !item.bundleID.isEmpty && title == item.bundleID { return true }
        var axItem = item
        axItem.window = nil
        return title.isEmpty && item.bundleID == "com.apple.controlcenter" &&
            SystemComponentPolicy.identity(for: axItem)?.component == real.title.lowercased() && !real.title.isEmpty
    }

    static func match(_ item: MenuItem, in windows: [ItemWindow]) -> ItemWindow? {
        let candidates = windows.filter {
            ($0.ownerPID == item.pid || $0.ownerBundleID == "com.apple.controlcenter") &&
            // AX describes the content (e.g. 22x22 Wi-Fi); the host window includes
            // menu-bar padding (32x30). Match centered bounds, not identical sizes.
            abs($0.frame.midX - item.frame.midX) <= 2 && abs($0.frame.midY - item.frame.midY) <= 2 &&
            abs($0.frame.width - item.frame.width) <= 12 && abs($0.frame.height - item.frame.height) <= 12
        }
        if candidates.count == 1 { return candidates[0] }
        // A source AX identity plus one visible host can disambiguate its stale
        // same-position replica. Visibility alone is not enough to choose a window.
        let visible = candidates.filter(\.isOnScreen)
        guard visible.count == 1, let real = visible.first else { return nil }
        var axItem = item
        axItem.window = nil
        let axIdentified = item.bundleID == "com.apple.controlcenter" &&
            SystemComponentPolicy.identity(for: axItem)?.component == real.title.lowercased()
        let nativeIdentified = item.bundleID.isEmpty && item.window?.id == real.id &&
            real.ownerBundleID == "com.apple.controlcenter" && !real.title.isEmpty &&
            !["Item-0", "statusItem"].contains(real.title)
        guard candidates.filter({ $0.id != real.id }).allSatisfy({ candidate in
            candidate.isInactiveReplica(of: real, item: item) ||
                (!candidate.isOnScreen && candidate.ownerPID == real.ownerPID && candidate.title.isEmpty &&
                 (axIdentified || nativeIdentified))
        }) else { return nil }
        return real
    }
}
