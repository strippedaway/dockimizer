import Cocoa
import CoreGraphics

final class DockClickMonitor {

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var selfPtr: UnsafeMutableRawPointer?

    var isRunning: Bool { eventTap != nil }

    // Tracks what the previous click did so the second mouseDown of a double-click can
    // "complete" the intended action rather than being blindly swallowed.
    // Cleared on every fresh click (clickState=1) and on every click-2 handling.
    private enum LastAction {
        case minimizedOne(bundleID: String)
        case restoredAll
    }
    private var lastAction: LastAction?

    private let geometry = DockGeometry()
    private let hitTester = DockAXHitTest()
    private let minimizer = WindowMinimizer()

    func start() {
        NSLog("[Dockimizer] startMonitor called, AXTrusted=%d", AXIsProcessTrusted() ? 1 : 0)

        let ptr = Unmanaged.passRetained(self).toOpaque()
        selfPtr = ptr

        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,  // session level also sees clicks from Screen Sharing / remote control
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)
                | CGEventMask(1 << CGEventType.leftMouseUp.rawValue),
            callback: tapCallback,
            userInfo: ptr
        )

        guard let tap = eventTap else {
            NSLog("[Dockimizer] CGEvent.tapCreate FAILED — tap is nil. Grant Accessibility permission and relaunch.")
            Unmanaged<DockClickMonitor>.fromOpaque(ptr).release()
            selfPtr = nil
            return
        }

        NSLog("[Dockimizer] CGEvent tap created successfully")
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let src = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        if let ptr = selfPtr {
            Unmanaged<DockClickMonitor>.fromOpaque(ptr).release()
            selfPtr = nil
        }
    }

    func reenableTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    // MARK: - Click handling
    //
    // Acts on mouse RELEASE, not press. Swallowing the mouseDown meant the Dock
    // never saw a drag start, so an open app's icon could not be moved. Now the
    // press always goes to the Dock, and the action runs on release only if the
    // pointer stayed put and the press was short (a long press opens the Dock
    // menu). The action is deferred a moment so the Dock finishes the click first.
    //
    // What to do is decided at PRESS time, from the window state then: the Dock's
    // own handling of the click un-minimizes a window, so checking at release
    // would read a "restore" click as "minimize" and the window would bounce back.
    private enum Planned { case minimizeFocused, restoreFront, restoreBackground }

    private struct Pending {
        let bundleID: String
        let start: CGPoint
        let time: Date
        let plan: Planned
    }
    private var pending: Pending?
    private var swallowNextUp = false
    private let dragThreshold: CGFloat = 5
    private let longPress: TimeInterval = 0.45

    func handle(type: CGEventType, event: CGEvent) -> CGEvent? {
        switch type {
        case .leftMouseDown:    return handleMouseDown(event: event)
        case .leftMouseDragged: handleDragged(event: event); return event
        case .leftMouseUp:      return handleMouseUp(event: event)
        default:                return event
        }
    }

    private func handleMouseDown(event: CGEvent) -> CGEvent? {
        pending = nil
        swallowNextUp = false
        let point = event.location
        guard geometry.isInDockRegion(point: point) else { return event }

        // Second press of a double-click: complete the action started by click 1.
        // Swallowed (with its release) so the Dock doesn't undo it.
        let clickState = event.getIntegerValueField(.mouseEventClickState)
        if clickState >= 2, let last = lastAction {
            lastAction = nil
            switch last {
            case .minimizedOne(let bundleID):
                NSLog("[Dockimizer] double-click — minimizing remaining windows of %@", bundleID)
                minimizer.minimizeAllWindows(bundleID: bundleID)
            case .restoredAll:
                NSLog("[Dockimizer] double-click after restore — swallowing")
            }
            swallowNextUp = true
            return nil
        }
        lastAction = nil

        guard let clickedID = hitTester.bundleID(at: point) else { return event }
        let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        NSLog("[Dockimizer] press clicked=%@ frontmost=%@", clickedID, frontID)
        let plan: Planned
        if clickedID != frontID {
            guard minimizer.allWindowsMinimized(bundleID: clickedID) else { return event }
            plan = .restoreBackground
        } else {
            guard minimizer.appHasMinimizableWindows() else { return event }
            plan = minimizer.allWindowsMinimized() ? .restoreFront : .minimizeFocused
        }
        pending = Pending(bundleID: clickedID, start: point, time: Date(), plan: plan)
        return event   // always let the Dock see the press, so drags work
    }

    private func handleDragged(event: CGEvent) {
        guard let p = pending else { return }
        let d = hypot(event.location.x - p.start.x, event.location.y - p.start.y)
        if d > dragThreshold {
            NSLog("[Dockimizer] drag detected — leaving it to the Dock")
            pending = nil
        }
    }

    private func handleMouseUp(event: CGEvent) -> CGEvent? {
        if swallowNextUp { swallowNextUp = false; return nil }
        guard let p = pending else { return event }
        pending = nil
        let d = hypot(event.location.x - p.start.x, event.location.y - p.start.y)
        guard d <= dragThreshold, Date().timeIntervalSince(p.time) < longPress else {
            NSLog("[Dockimizer] moved or long press — no action")
            return event
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.performClick(p)
        }
        return event
    }

    private func performClick(_ p: Pending) {
        let id = p.bundleID
        switch p.plan {
        case .restoreBackground:
            NSLog("[Dockimizer] restoring non-frontmost %@", id)
            minimizer.restoreAllMinimized(bundleID: id)
            lastAction = .restoredAll
        case .restoreFront:
            NSLog("[Dockimizer] restoring all windows of %@", id)
            minimizer.restoreAllMinimized(bundleID: id)
            lastAction = .restoredAll
        case .minimizeFocused:
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id else { return }
            NSLog("[Dockimizer] minimizing focused window")
            minimizer.minimizeFrontKeyWindow()
            lastAction = .minimizedOne(bundleID: id)
        }
    }
}

// Top-level C callback required by CGEventTap API — cannot be a method or closure
private func tapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let ptr = userInfo else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<DockClickMonitor>.fromOpaque(ptr).takeUnretainedValue()

    // System disables tap after a slow callback; re-enable immediately
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        monitor.reenableTap()
        return Unmanaged.passUnretained(event)
    }

    if let result = monitor.handle(type: type, event: event) {
        return Unmanaged.passUnretained(result)
    }
    return nil
}
