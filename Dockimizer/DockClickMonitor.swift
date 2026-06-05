import Cocoa
import CoreGraphics

final class DockClickMonitor {

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var selfPtr: UnsafeMutableRawPointer?

    var isRunning: Bool { eventTap != nil }

    // Set when we act on a click; cleared on the next fresh click (clickState=1).
    // Used to swallow the second mouseDown of a double-click without re-querying the hit tester
    // (the Dock may have reflowed after a minimize animation, making the hit test unreliable).
    private var lastActionID: String?

    private let geometry = DockGeometry()
    private let hitTester = DockAXHitTest()
    private let minimizer = WindowMinimizer()

    func start() {
        NSLog("[Dockimizer] startMonitor called, AXTrusted=%d", AXIsProcessTrusted() ? 1 : 0)

        let ptr = Unmanaged.passRetained(self).toOpaque()
        selfPtr = ptr

        eventTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.leftMouseDown.rawValue),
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

    // Called by the C tap callback on the main run loop
    func handleMouseDown(event: CGEvent) -> CGEvent? {
        let point = event.location
        guard geometry.isInDockRegion(point: point) else { return event }

        // Second click of a double-click: swallow only if we acted on the first.
        // Checked before hit-testing because the Dock may have reflowed after a minimize
        // animation (new minimized icon shifts positions), making hit test unreliable here.
        let clickState = event.getIntegerValueField(.mouseEventClickState)
        if clickState >= 2 {
            if lastActionID != nil {
                NSLog("[Dockimizer] double-click second tap — swallowing")
                lastActionID = nil
                return nil
            }
            return event
        }

        // Fresh click: clear state from any previous action before processing.
        lastActionID = nil

        guard let clickedID = hitTester.bundleID(at: point) else { return event }
        let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        NSLog("[Dockimizer] clicked=%@ frontmost=%@", clickedID, frontID)

        // Non-frontmost app clicked.
        // macOS 16 Dock no longer auto-restores minimized windows on icon click,
        // so restore via AX then pass through to let the Dock handle activation.
        guard clickedID == frontID else {
            if minimizer.allWindowsMinimized(bundleID: clickedID) {
                NSLog("[Dockimizer] restoring non-frontmost %@", clickedID)
                minimizer.restoreAllMinimized(bundleID: clickedID)
                lastActionID = clickedID
            }
            return event  // pass through — Dock activates the app
        }

        // Frontmost app, no standard windows → pass through (Finder opens new window, etc.)
        guard minimizer.appHasMinimizableWindows() else {
            NSLog("[Dockimizer] no minimizable windows — passing through")
            return event
        }

        // All windows minimized → restore
        if minimizer.allWindowsMinimized() {
            NSLog("[Dockimizer] restoring all windows")
            minimizer.restoreAllMinimized()
            lastActionID = clickedID
            return nil
        }

        // Visible focused window → minimize it; repeat until all minimized, then restore fires
        NSLog("[Dockimizer] minimizing focused window")
        minimizer.minimizeFrontKeyWindow()
        lastActionID = clickedID
        return nil
    }
}

// Top-level C callback required by CGEventTap API — cannot be a method or closure
private func tapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let ptr = userInfo else { return Unmanaged.passRetained(event) }
    let monitor = Unmanaged<DockClickMonitor>.fromOpaque(ptr).takeUnretainedValue()

    // System disables tap after a slow callback; re-enable immediately
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        monitor.reenableTap()
        return Unmanaged.passRetained(event)
    }

    guard type == .leftMouseDown else { return Unmanaged.passRetained(event) }

    if let result = monitor.handleMouseDown(event: event) {
        return Unmanaged.passRetained(result)
    }
    return nil
}
