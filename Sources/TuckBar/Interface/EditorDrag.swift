import Foundation

/// A drag only edits this preview state. Native changes happen once, on a valid drop.
struct EditorDrag: Equatable {
    let sourceID: String
    let width: CGFloat
    var destination: MenuSection?
    var index: Int

    func accepts(_ section: MenuSection, canHide: Bool) -> Bool {
        section == .visible || (sourceID != MenuGroups.toggleID && canHide)
    }

    static func insertion(at x: CGFloat, widths: [CGFloat], origin: CGFloat = 0) -> Int {
        var edge = origin
        for (index, width) in widths.enumerated() {
            if x < edge + width / 2 { return index }
            edge += width
        }
        return widths.count
    }
}
