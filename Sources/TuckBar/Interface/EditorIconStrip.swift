import AppKit
import SwiftUI
import os

struct EditorIconStrip: NSViewRepresentable {
    let section: MenuSection
    @ObservedObject var model: AppModel

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = EditorScrollView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        let strip = IconStripView()
        strip.model = model; strip.section = section
        scroll.documentView = strip
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let strip = scroll.documentView as? IconStripView else { return }
        strip.model = model; strip.section = section
        strip.reload(minimumWidth: scroll.contentSize.width)
    }
}

@MainActor
private final class EditorScrollView: MenuBarScrollView {
    override func layout() {
        super.layout()
        (documentView as? IconStripView)?.reload(minimumWidth: contentSize.width)
    }


}

@MainActor
private final class IconStripView: NSView, NSDraggingSource {
    static let pasteboardType = NSPasteboard.PasteboardType("local.tuckbar.editor.item")
    weak var model: AppModel?
    var section: MenuSection = .visible
    private var slots: [(item: MenuItem?, rect: CGRect)] = []
    private var pressed: MenuItem?
    private var downPoint = CGPoint.zero
    private var selected: MenuItem?
    private var drawFrom: [String: CGRect] = [:]
    private var drawTargets: [String: CGRect] = [:]
    private var animationStart = Date.distantPast
    private var animationTimer: Timer?
    private var contentOriginX: CGFloat = 0
    private var hasLaidOut = false

    private func animatedRect(_ id: String, target: CGRect) -> CGRect {
        let progress = min(1, Date().timeIntervalSince(animationStart) / 0.12)
        guard progress < 1, let from = drawFrom[id] else { return target }
        let eased = progress * progress * (3 - 2 * progress)
        return CGRect(x: from.minX + (target.minX - from.minX) * eased, y: target.minY,
                      width: target.width, height: target.height)
    }
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([Self.pasteboardType])
        setAccessibilityRole(.list)
    }
    required init?(coder: NSCoder) { nil }

    func reload(minimumWidth: CGFloat) {
        guard let model else { return }
        // Native moves publish transient coordinates. Keep the editor's existing
        // slots until the operation ends instead of animating those intermediate states.
        guard !model.isMoving || !hasLaidOut else { return }
        let clip = enclosingScrollView?.contentView
        let distanceFromRight = hasLaidOut ? max(0, frame.width - (clip?.bounds.maxX ?? frame.width)) : 0
        let height = model.editorRowHeight
        let drag = model.editorDrag
        let members = model.editorItems(in: section).filter { $0.id != drag?.sourceID }
        slots = []; var x: CGFloat = 0
        for index in 0...members.count {
            if let drag, drag.destination == section, min(drag.index, members.count) == index {
                slots.append((nil, CGRect(x: x, y: 2, width: drag.width, height: height - 4)))
                x += drag.width
            }
            if index < members.count {
                let item = members[index]
                slots.append((item, CGRect(x: x, y: (height - item.frame.height) / 2,
                                          width: item.frame.width, height: item.frame.height)))
                x += item.frame.width
            }
        }
        let size = NSSize(width: max(x, minimumWidth), height: height)
        contentOriginX = max(0, size.width - x)
        slots = slots.map { ($0.item, $0.rect.offsetBy(dx: contentOriginX, dy: 0)) }
        let targets = Dictionary(slots.map { ($0.item?.id ?? "placeholder", $0.rect) }, uniquingKeysWith: { first, _ in first })
        if targets != drawTargets {
            drawFrom = drawTargets.mapValues { $0 }
            animationStart = Date()
            drawTargets = targets
            animationTimer?.invalidate()
            if model.editorDrag != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                animationTimer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
                    MainActor.assumeIsolated {
                        guard let self else { timer.invalidate(); return }
                        self.needsDisplay = true
                        if Date().timeIntervalSince(self.animationStart) >= 0.12 { timer.invalidate() }
                    }
                }
                RunLoop.main.add(animationTimer!, forMode: .common)
            } else { animationStart = .distantPast }
        }
        if frame.size != size { setFrameSize(size) }
        if let clip {
            let maximum = max(0, size.width - clip.bounds.width)
            let origin = CGPoint(x: max(0, maximum - distanceFromRight), y: 0)
            if clip.bounds.origin != origin {
                clip.scroll(to: origin)
                enclosingScrollView?.reflectScrolledClipView(clip)
            }
        }
        hasLaidOut = true
        removeAllToolTips()
        for slot in slots {
            if let item = slot.item {
                let note = model.editorImage(for: item) == nil ? L10n.t(" · 当前图像不可用") :
                    (model.preview?.cachedIDs.contains(item.id) == true ? L10n.t(" · 上次读取的图像") : "")
                addToolTip(slot.rect, owner: "\(item.appName) · \(item.title)\(note)" as NSString, userData: nil)
            }
        }
        setAccessibilityChildren(slots.compactMap { slot -> NSAccessibilityElement? in
            guard let item = slot.item else { return nil }
            return NSAccessibilityElement.element(withRole: .button,
                frame: window?.convertToScreen(convert(slot.rect, to: nil)) ?? .zero,
                label: L10n.t("%@，%@", item.appName, section.title), parent: self) as? NSAccessibilityElement
        })
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let model else { return }
        for slot in slots {
            guard let item = slot.item else {
                NSColor.controlAccentColor.withAlphaComponent(0.13).setFill()
                NSBezierPath(roundedRect: slot.rect.insetBy(dx: 2, dy: 2), xRadius: 4, yRadius: 4).fill()
                continue
            }
            if let image = model.editorImage(for: item), image.size.width > 0, image.size.height > 0 {
                let target = animatedRect(item.id, target: slot.rect)
                let scale = min(1, target.width / image.size.width, target.height / image.size.height)
                let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
                let rect = CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2,
                                  width: size.width, height: size.height)
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
                (item.appName as NSString).draw(in: slot.rect, withAttributes: [
                    .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style])
            }
        }
        if slots.isEmpty {
            let text = section == .disabled ? L10n.t("将无需日常展开的图标拖到这里") : L10n.t("将图标拖到这里")
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]
            let width = (text as NSString).size(withAttributes: attributes).width
            (text as NSString).draw(at: CGPoint(x: max(8, bounds.width - width - 8), y: (bounds.height - 14) / 2), withAttributes: attributes)
        }
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
        pressed = slots.first { $0.rect.insetBy(dx: 0, dy: -8).contains(downPoint) }?.item
    }
    override func mouseDragged(with event: NSEvent) {
        guard let model, model.canArrange, let item = pressed,
              item.canMove else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - downPoint.x, point.y - downPoint.y) > 3,
              let slot = slots.first(where: { $0.item?.id == item.id }) else { return }
        pressed = nil
        let pasteboard = NSPasteboardItem()
        pasteboard.setString(item.id, forType: Self.pasteboardType)
        let dragging = NSDraggingItem(pasteboardWriter: pasteboard)
        let contents = model.editorImage(for: item) ?? NSImage(size: slot.rect.size, flipped: true) { rect in
            (item.appName as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
            return true
        }
        dragging.setDraggingFrame(slot.rect, contents: contents)
        let index = model.editorItems(in: section).firstIndex { $0.id == item.id } ?? 0
        model.draggedID = item.id
        model.editorDrag = EditorDrag(sourceID: item.id, width: item.frame.width, destination: section, index: index)
        let session = beginDraggingSession(with: [dragging], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").notice(
            "editor session ended operation=\(operation.rawValue, privacy: .public) nativeMoving=\(self.model?.isMoving == true, privacy: .public)")
        model?.editorDrag = nil; model?.draggedID = nil
    }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    private func updateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let model, model.canArrange, var drag = model.editorDrag,
              sender.draggingPasteboard.string(forType: Self.pasteboardType) == drag.sourceID,
              let item = model.editorItem(drag.sourceID),
              drag.accepts(section, canHide: item.canHide),
              section != .disabled || model.canDisable(item) else {
            model?.editorDrag?.destination = nil
            return []
        }
        if let event = NSApp.currentEvent { _ = autoscroll(with: event) }
        let x = convert(sender.draggingLocation, from: nil).x
        let placeholder = slots.firstIndex(where: { $0.item == nil }).map {
            (index: slots[..<$0].compactMap(\.item).count, frame: slots[$0].rect)
        }
        let members = model.editorItems(in: section).filter { $0.id != drag.sourceID }
        drag.updateDestination(section, at: x, widths: members.map { $0.frame.width }, origin: contentOriginX, placeholder: placeholder)
        model.editorDrag = drag
        return .move
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrop(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrop(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        if model?.editorDrag?.destination == section { model?.editorDrag?.destination = nil }
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { updateDrop(sender) == .move }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let model, let drag = model.editorDrag, drag.destination == section else {
            Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").notice(
                "editor drop rejected row=\(self.section.rawValue, privacy: .public) destination=\(self.model?.editorDrag?.destination?.rawValue ?? "none", privacy: .public)")
            return false
        }
        model.commitEditorDrop(drag)
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let item = slots.first(where: { $0.rect.insetBy(dx: 0, dy: -8).contains(point) })?.item,
              let model else { return nil }
        selected = item
        let menu = NSMenu()
        for (index, destination) in MenuSection.allCases.enumerated() where destination != section {
            let entry = NSMenuItem(title: L10n.t("移到%@", destination.title), action: #selector(moveSelection(_:)), keyEquivalent: "")
            entry.target = self; entry.tag = index
            entry.isEnabled = model.canArrange && (destination == .visible || item.canHide) &&
                (destination != .disabled || model.canDisable(item)) && (item.canMove)
            menu.addItem(entry)
        }
        do {
            menu.addItem(.separator())
            for (offset, title) in [(-1, L10n.t("向左移动")), (1, L10n.t("向右移动"))] {
                let entry = NSMenuItem(title: title, action: #selector(nudgeSelection(_:)), keyEquivalent: "")
                entry.target = self; entry.tag = offset
                let members = model.editorItems(in: section)
                let index = members.firstIndex { $0.id == item.id } ?? -2
                entry.isEnabled = model.canArrange && item.canMove && members.indices.contains(index + offset)
                menu.addItem(entry)
            }
        }
        menu.autoenablesItems = false
        return menu
    }
    @objc private func nudgeSelection(_ sender: NSMenuItem) {
        guard let selected, let model, let index = model.editorItems(in: section).firstIndex(where: { $0.id == selected.id }) else { return }
        model.commitEditorDrop(EditorDrag(sourceID: selected.id, width: selected.frame.width,
                                         destination: section, index: index + sender.tag))
    }
    @objc private func moveSelection(_ sender: NSMenuItem) {
        guard let item = selected, let model else { return }
        let destination = MenuSection.allCases[sender.tag]
        model.commitEditorDrop(EditorDrag(sourceID: item.id, width: item.frame.width,
                                         destination: destination, index: model.editorItems(in: destination).count))
    }
}
