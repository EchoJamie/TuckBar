import AppKit

enum MenuBarScrollRegion {
    // Cheap prefilter before reading native windows, independent of cached hosts.
    static func display(at point: CGPoint, displays: [CGRect]) -> CGRect? {
        displays.first { CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: min(64, $0.height)).contains(point) }
    }

    static func contains(_ point: CGPoint, display: CGRect, windows: [ItemWindow], toggleLength: CGFloat) -> Bool {
        let toggles = windows.filter {
            $0.isTuckBarControl && $0.isOnScreen && display.contains($0.frame) &&
            $0.frame.maxY <= display.minY + 64 &&
            $0.title != "TuckBar.Divider" && $0.title != "TuckBar.AlwaysHidden" &&
            $0.frame.width >= toggleLength && $0.frame.width <= toggleLength + 12
        }
        return toggles.contains {
            CGRect(x: display.minX, y: display.minY, width: display.width, height: $0.frame.maxY - display.minY).contains(point)
        }
    }
}

struct CollectionTriggerPreferences: Equatable {
    static let clickKey = "clickToToggle"
    static let scrollKey = "scrollToToggle"
    var click: Bool
    var scroll: Bool

    init(values: [String: Any] = [:]) {
        click = values[Self.clickKey] as? Bool ?? true
        scroll = values[Self.scrollKey] as? Bool ?? false
    }

    var storedValues: [String: Bool] { [Self.clickKey: click, Self.scrollKey: scroll] }
}

/// Consume vertical intent once per gesture; inertial tails never change state.
/// Signed deltas follow macOS scrolling preferences, as does the native menu bar.
struct MenuBarScrollGesture {
    private var total: CGFloat = 0
    private var lastTime: TimeInterval?
    private var fired = false

    mutating func reset() { total = 0; lastTime = nil; fired = false }

    mutating func target(deltaX: CGFloat, deltaY: CGFloat, precise: Bool,
                         timestamp: TimeInterval, began: Bool = false, ended: Bool = false,
                         momentum: Bool = false, eligible: Bool = true) -> Bool? {
        guard eligible, deltaX.isFinite, deltaY.isFinite, timestamp.isFinite else { reset(); return nil }
        if momentum { return nil }
        if ended { reset(); return nil }
        if began || lastTime.map({ timestamp - $0 > 0.25 || timestamp < $0 }) == true { reset() }
        guard abs(deltaY) > abs(deltaX) else { return nil }
        // Wheels have no gesture phases; reversing the wheel starts new intent.
        if !precise && total * deltaY < 0 { reset() }
        lastTime = timestamp
        guard !fired else { return nil }
        total += deltaY
        guard abs(total) >= (precise ? 10 : 1) else { return nil }
        fired = true
        // Direction corrected from user feedback: positive native delta tucks;
        // negative reveals. NSEvent already applies the system scroll preference.
        return total > 0
    }
}
