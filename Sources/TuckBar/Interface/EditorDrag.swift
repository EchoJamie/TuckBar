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

    mutating func updateDestination(_ section: MenuSection, at point: CGFloat, widths: [CGFloat], origin: CGFloat,
                                    placeholder: (index: Int, frame: CGRect)?) {
        // Re-entering can precede SwiftUI's removal of the old placeholder.
        // Accepting its visual slot must also restore a valid destination.
        destination = section
        if let placeholder, point >= placeholder.frame.minX, point <= placeholder.frame.maxX {
            index = min(max(0, placeholder.index), widths.count)
            return
        }
        let x = placeholder.map { point > $0.frame.maxX ? point - $0.frame.width : point } ?? point
        index = Self.insertion(at: x, widths: widths, origin: origin)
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
