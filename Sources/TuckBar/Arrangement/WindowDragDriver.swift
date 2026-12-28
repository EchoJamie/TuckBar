import AppKit
import ApplicationServices
import os

/// Compatibility metadata understood by macOS menu extras. Field 0x33 is undocumented;
/// keep it confined to this adapter, and require a real layout read-back after every gesture.
enum WindowGesture {
    static let windowField = CGEventField(rawValue: 0x33)!

    static func event(type: CGEventType, point: CGPoint, window: ItemWindow, recipient: pid_t,
                      source: CGEventSource) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left) else { return nil }
        event.flags = type == .leftMouseDown ? .maskCommand : []
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(recipient))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
        event.setIntegerValueField(windowField, value: Int64(window.id))
        event.setIntegerValueField(.eventSourceUserData, value: Int64.random(in: 1...Int64.max))
        return event
    }
}

enum WindowDragFailure: LocalizedError {
    case unavailable, delivery, pickup
    var errorDescription: String? {
        switch self {
        case .unavailable: return L10n.t("图标窗口已变化，请刷新后重试。")
        case .delivery: return L10n.t("macOS 未接收图标移动事件，请刷新后重试。")
        case .pickup: return L10n.t("macOS 尚未提起图标，已停止移动，请重试。")
        }
    }
}

@MainActor
enum WindowDragDriver {
    static func move(source item: MenuItem, target: MenuItem, placement: Placement) async throws {
        guard AXIsProcessTrusted() else { throw DragError.permission }
        guard item.canMove, let window = item.window, let targetWindow = target.window else { throw WindowDragFailure.unavailable }
        let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
        guard NSEvent.pressedMouseButtons == 0,
              CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty else { throw DragError.mouseBusy }
        guard let initialFrame = NativeMenuWindows.frame(of: window.id),
              let targetFrame = NativeMenuWindows.frame(of: targetWindow.id) else { throw WindowDragFailure.unavailable }
        guard let cursor = CGEvent(source: nil)?.location, let source = CGEventSource(stateID: .hidSystemState),
              let down = WindowGesture.event(type: .leftMouseDown, point: CGPoint(x: -32000, y: -32000),
                                             window: window, recipient: window.ownerPID, source: source),
              let release = WindowGesture.event(type: .leftMouseUp, point: CGPoint(x: item.frame.midX, y: item.frame.midY),
                                                window: window, recipient: window.ownerPID, source: source) else { throw DragError.eventCreation }
        // Freeze identities before pickup. During a native drag the placeholder,
        // live frame and window-list snapshot need not agree.
        // The far-away press is addressed to an exact window, so offscreen icons need no screen hit test.
        var completed = false
        var pressAttempted = false
        var userMoved = false
        var acceptsTakeover = false
        var cursorToRestore = cursor
        let started = ProcessInfo.processInfo.systemUptime
        var phase = "down-delivery"
        var pickupSamples = 0
        var pickupFrame = initialFrame
        let log = Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle")
        let observeMouse: (NSEvent) -> Void = { event in
            guard let event = event.cgEvent,
                  event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()) else { return }
            cursorToRestore = event.location
            if acceptsTakeover { userMoved = true }
        }
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: observeMouse)
        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { event in
            observeMouse(event)
            return event
        }
        defer {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            // Only an explicit editor gesture enters this driver. Return the
            // pointer after acknowledged release, using the user's latest real
            // movement rather than overwriting it with a pre-gesture position.
            if pressAttempted { CGWarpMouseCursorPosition(cursorToRestore) }
        }
        source.localEventsSuppressionInterval = 0
        let permittedEvents: CGEventFilterMask = [.permitLocalKeyboardEvents, .permitSystemDefinedEvents, .permitLocalMouseEvents]
        source.setLocalEventsFilterDuringSuppressionState(permittedEvents, state: .eventSuppressionStateRemoteMouseDrag)
        source.setLocalEventsFilterDuringSuppressionState(permittedEvents, state: .eventSuppressionStateSuppressionInterval)
        do {
            try Task.checkCancellation()
            pressAttempted = true
            try await ItemEventDelivery(event: down, pid: window.ownerPID).send()
            phase = "pickup"
            // Delivery acknowledges the queue, not pickup. Require the live server
            // frame to change before releasing; never drop on a timed-out pickup.
            let pickupDeadline = ContinuousClock.now.advanced(by: .milliseconds(50))
            var pickedUp = false
            repeat {
                try Task.checkCancellation()
                guard !userMoved else { throw DragError.interrupted }
                guard let picked = NativeMenuWindows.frame(of: window.id) else {
                    throw WindowDragFailure.unavailable
                }
                pickupSamples += 1; pickupFrame = picked
                if picked != initialFrame { pickedUp = true; break }
                try await Task.sleep(nanoseconds: 5_000_000)
            } while ContinuousClock.now < pickupDeadline
            guard pickedUp else { throw WindowDragFailure.pickup }
            log.notice("native pickup source=\(item.id, privacy: .public) samples=\(pickupSamples, privacy: .public) ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public) initial=\(String(describing: initialFrame), privacy: .public) picked=\(String(describing: pickupFrame), privacy: .public)")
            acceptsTakeover = true
            guard !userMoved else { throw DragError.interrupted }
            phase = "target-read"
            guard AXIsProcessTrusted(),
                  let currentTarget = ItemWindow.readMenuBar().first(where: { $0.id == targetWindow.id && $0.ownerPID == targetWindow.ownerPID }),
                  let dropFrame = NativeMenuWindows.frame(of: targetWindow.id) else {
                throw WindowDragFailure.unavailable
            }
            var landingTarget = target
            landingTarget.frame = targetFrame
            let endpoint = LayoutRules.nativeEndpoint(sourceFrame: initialFrame, target: landingTarget, placement: placement)
            Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").notice(
                "native drop source=\(item.id, privacy: .public) window=\(window.id, privacy: .public) target=\(target.id, privacy: .public) beforeX=\(targetFrame.minX, privacy: .public) liveX=\(dropFrame.minX, privacy: .public) endpoint=\(endpoint.x, privacy: .public)")
            guard let up = WindowGesture.event(type: .leftMouseUp, point: endpoint,
                                               window: currentTarget, recipient: window.ownerPID, source: source) else { throw DragError.eventCreation }
            try Task.checkCancellation()
            phase = "up-delivery"
            try await ItemEventDelivery(event: up, pid: window.ownerPID).send()
            completed = true
            guard !userMoved else { throw DragError.interrupted }
            // The owner can acknowledge mouse-up before the dragged window returns
            // to the menu bar. Do not start identity discovery in that transient gap.
            phase = "landing"
            let dropDeadline = ContinuousClock.now.advanced(by: .milliseconds(100))
            repeat {
                try Task.checkCancellation()
                if let landed = NativeMenuWindows.frame(of: window.id),
                   abs(landed.midY - targetFrame.midY) < 4,
                   ItemWindow.readMenuBar().contains(where: { $0.id == window.id && $0.ownerPID == window.ownerPID }) { return }
                try await Task.sleep(nanoseconds: 5_000_000)
            } while ContinuousClock.now < dropDeadline
            throw ArrangementFailure.incomplete
        } catch {
            // Observe the frame without altering the pickup deadline or retrying.
            // A late change here can distinguish delayed pickup from no pickup.
            let cleanupFrame = NativeMenuWindows.frame(of: window.id)
            if pressAttempted && !completed {
                // Cancellation cannot skip releasing a native drag. An independent,
                // bounded task awaits release before the pointer is handed back.
                let cleanup = Task { @MainActor in
                    do { try await ItemEventDelivery(event: release, pid: window.ownerPID).send() }
                    catch {
                        Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").error(
                            "native release failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
                await cleanup.value
            }
            log.notice("native failed source=\(item.id, privacy: .public) phase=\(phase, privacy: .public) error=\(error.localizedDescription, privacy: .public) ms=\((ProcessInfo.processInfo.systemUptime - started) * 1000, privacy: .public) samples=\(pickupSamples, privacy: .public) initial=\(String(describing: initialFrame), privacy: .public) observed=\(String(describing: pickupFrame), privacy: .public) beforeCleanup=\(String(describing: cleanupFrame), privacy: .public) userMoved=\(userMoved, privacy: .public)")
            throw error
        }
    }
}

/// Native menu-bar dragging needs the session event path as well as owner
/// delivery. A PID-only acknowledgement does not mean WindowServer picked up
/// the item. Observe the tagged event at both stages; never consume user input.
@MainActor
private final class ItemEventDelivery {
    private let event: CGEvent
    private let pid: pid_t
    private var continuation: CheckedContinuation<Void, Error>?
    private var ports: [CFMachPort] = []
    private var runLoopSources: [CFRunLoopSource] = []
    private var traversedSession = false
    private var timeout: Timer?
    private let started = ProcessInfo.processInfo.systemUptime
    private var route: [String] = []

    init(event: CGEvent, pid: pid_t) { self.event = event; self.pid = pid }

    func send() async throws {
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                install()
            }
        } onCancel: {
            Task { @MainActor in self.finish(CancellationError()) }
        }
    }

    private func install() {
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let ownerCallback: CGEventTapCallBack = { _, type, event, pointer in
            guard let pointer else { return Unmanaged.passUnretained(event) }
            return MainActor.assumeIsolated {
                Unmanaged<ItemEventDelivery>.fromOpaque(pointer).takeUnretainedValue().receive(type: type, event: event, origin: "owner")
            }
        }
        let sessionCallback: CGEventTapCallBack = { _, type, event, pointer in
            guard let pointer else { return Unmanaged.passUnretained(event) }
            return MainActor.assumeIsolated {
                Unmanaged<ItemEventDelivery>.fromOpaque(pointer).takeUnretainedValue().receive(type: type, event: event, origin: "session")
            }
        }
        guard let ownerTap = CGEvent.tapCreateForPid(pid: pid, place: .tailAppendEventTap, options: .listenOnly,
                                                     eventsOfInterest: 1 << event.type.rawValue, callback: ownerCallback, userInfo: pointer) else {
            finish(WindowDragFailure.delivery); return
        }
        ports.append(ownerTap)
        guard let sessionTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: 1 << event.type.rawValue, callback: sessionCallback, userInfo: pointer) else {
            finish(WindowDragFailure.delivery); return
        }
        ports.append(sessionTap)
        for port in ports {
            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
                finish(WindowDragFailure.delivery); return
            }
            runLoopSources.append(source)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
        }
        let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish(WindowDragFailure.delivery) }
        }
        timeout = timer
        RunLoop.main.add(timer, forMode: .common)
        event.post(tap: .cgSessionEventTap)
    }

    private func receive(type: CGEventType, event received: CGEvent, origin: String) -> Unmanaged<CGEvent>? {
        guard continuation != nil else { return Unmanaged.passUnretained(received) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            finish(WindowDragFailure.delivery)
            return Unmanaged.passUnretained(received)
        }
        let token = received.getIntegerValueField(.eventSourceUserData)
        if type == event.type && token == event.getIntegerValueField(.eventSourceUserData) {
            route.append("\(origin)@\((ProcessInfo.processInfo.systemUptime - started) * 1000)")
            if !traversedSession {
                traversedSession = true
                event.postToPid(pid)
            } else { finish(nil) }
        }
        return Unmanaged.passUnretained(received)
    }

    private func finish(_ error: Error?) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.invalidate()
        timeout = nil
        for port in ports { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        for source in runLoopSources { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        ports = []; runLoopSources = []
        Logger(subsystem: "local.tuckbar.preview", category: "CollectionToggle").notice(
            "native delivery type=\(self.event.type.rawValue, privacy: .public) window=\(self.event.getIntegerValueField(WindowGesture.windowField), privacy: .public) owner=\(self.pid, privacy: .public) route=\(self.route.joined(separator: ","), privacy: .public) result=\(error?.localizedDescription ?? "observed", privacy: .public)")
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
    }
}
