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
        standardWindows(of: app)
            .filter { isMinimized($0) }
            .forEach { AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
    }

    // Only standard windows (AXSubrole = AXStandardWindow).
    // This excludes Finder background windows, the desktop element, etc.
    // "AXStandardWindow" is the only subrole a regular user-visible window has.
    private func standardWindows(of app: NSRunningApplication?) -> [AXUIElement] {
        guard let app else { return [] }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &ref) == .success,
              let all = ref as? [AXUIElement] else { return [] }
        return all.filter { window in
            var r: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, "AXSubrole" as CFString, &r) == .success,
                  let sub = r as? String else { return false }
            return sub == "AXStandardWindow"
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
