import Cocoa
import ApplicationServices

final class WindowMinimizer {

    // MARK: - Public

    func appHasMinimizableWindows() -> Bool {
        !standardWindows(of: frontApp()).isEmpty
    }

    func allWindowsMinimized() -> Bool {
        allMinimized(for: frontApp())
    }

    func allWindowsMinimized(bundleID: String) -> Bool {
        allMinimized(for: app(bundleID))
    }

    func restoreAllMinimized() {
        restore(for: frontApp())
    }

    func restoreAllMinimized(bundleID: String) {
        restore(for: app(bundleID))
    }

    func minimizeAllWindows(bundleID: String) {
        guard let a = app(bundleID) else { return }
        standardWindows(of: a)
            .filter { !isMinimized($0) }
            .forEach { minimize($0) }
    }

    func minimizeFrontKeyWindow() {
        guard let a = frontApp() else { return }
        let el = AXUIElementCreateApplication(a.processIdentifier)
        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
           let win = winRef {
            minimize(win as! AXUIElement); return
        }
        if let first = standardWindows(of: a).first(where: { !isMinimized($0) }) {
            minimize(first)
        }
    }

    // MARK: - Private helpers

    private func frontApp() -> NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
    private func app(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first
    }

    private func allMinimized(for app: NSRunningApplication?) -> Bool {
        let wins = standardWindows(of: app)
        return !wins.isEmpty && wins.allSatisfy { isMinimized($0) }
    }

    private func restore(for app: NSRunningApplication?) {
        let wins = standardWindows(of: app).filter { isMinimized($0) }
        NSLog("[Dockimizer] restore: unminimizing %d windows", wins.count)
        // setMinimized=false un-minimizes without stealing focus; the Dock click that
        // triggered this call handles app activation via pass-through.
        wins.forEach { AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
    }

    // Returns user-visible, minimizable windows.
    // Inclusion list rather than exclusion: Finder's background/desktop element has an
    // unreadable subrole — an exclusion list would pass it through, breaking Finder.
    // AXDialog covers Safari and other apps that don't use AXStandardWindow.
    private func standardWindows(of app: NSRunningApplication?) -> [AXUIElement] {
        guard let app else { return [] }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &ref) == .success,
              let all = ref as? [AXUIElement] else { return [] }
        let included: Set<String> = ["AXStandardWindow", "AXDialog"]
        return all.filter { window in
            var r: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, "AXSubrole" as CFString, &r) == .success,
                  let sub = r as? String else { return false }
            return included.contains(sub)
        }
    }

    private func isMinimized(_ window: AXUIElement) -> Bool {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window, kAXMinimizedAttribute as CFString, &ref) == .success,
              let val = ref else { return false }
        if let n = val as? NSNumber { return n.boolValue }
        guard CFGetTypeID(val) == CFBooleanGetTypeID() else { return false }
        return CFBooleanGetValue(unsafeBitCast(val, to: CFBoolean.self))
    }

    private func minimize(_ window: AXUIElement) {
        let r = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        if r != .success { AXUIElementPerformAction(window, "AXMinimize" as CFString) }
    }
}
