import Cocoa
import CoreGraphics

final class DockClickMonitor {

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var selfPtr: UnsafeMutableRawPointer?

    var isRunning: Bool { eventTap != nil }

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
        NSLog("[Dockimizer] dock-region click at (%.1f, %.1f)", point.x, point.y)

        guard let clickedID = hitTester.bundleID(at: point) else {
            NSLog("[Dockimizer] AX hit-test returned nil — no bundle ID found at click point")
            return event
        }

        let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "<nil>"
        NSLog("[Dockimizer] clicked=%@ frontmost=%@", clickedID, frontID)

        guard clickedID == frontID else { return event }

        // Let Finder handle its own dock click when it has no open windows
        // (dock click with no windows = open a new Finder window, which we should not swallow)
        if clickedID == "com.apple.finder", !finderHasOpenWindows() {
            NSLog("[Dockimizer] Finder has no windows — passing click through")
            return event
        }

        // If the key window is already minimized, pass through so the dock restores it.
        // (After an AX minimize, frontmostApplication stays the same app, so without this
        // check we'd intercept the restore click and try to minimize again.)
        if minimizer.frontKeyWindowIsMinimized() {
            NSLog("[Dockimizer] window already minimized — passing through to restore")
            return event
        }

        NSLog("[Dockimizer] MATCH — minimizing")
        minimizer.minimizeFrontKeyWindow()
        return nil  // swallow the click — Dock never sees it
    }

    private func finderHasOpenWindows() -> Bool {
        guard let finder = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.finder").first else { return false }
        let appEl = AXUIElementCreateApplication(finder.processIdentifier)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &ref) == .success,
              let windows = ref as? [AXUIElement] else { return false }
        return !windows.isEmpty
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
