import Cocoa
import ApplicationServices

final class WindowMinimizer {

    // Returns true if the frontmost app's key window is currently minimized.
    // Used by DockClickMonitor to decide whether to swallow or pass through a click.
    func frontKeyWindowIsMinimized() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        let appEl = AXUIElementCreateApplication(app.processIdentifier)

        // Try the focused window first
        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
           let win = winRef {
            return isMinimized(win as! AXUIElement)
        }

        // No focused window (kAXErrorNoValue = all windows minimized).
        // Check first window in the list.
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement],
              let first = windows.first else { return false }
        return isMinimized(first)
    }

    func minimizeFrontKeyWindow() {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            NSLog("[Dockimizer] Minimize: no frontmost app")
            return
        }
        NSLog("[Dockimizer] Minimize: targeting pid=%d (%@)",
              app.processIdentifier, app.bundleIdentifier ?? "?")

        let appEl = AXUIElementCreateApplication(app.processIdentifier)

        var winRef: CFTypeRef?
        let focusResult = AXUIElementCopyAttributeValue(
            appEl, kAXFocusedWindowAttribute as CFString, &winRef)

        if focusResult == .success, let win = winRef {
            minimize(win as! AXUIElement)
            return
        }

        NSLog("[Dockimizer] Minimize: kAXFocusedWindowAttribute result=%d — trying windows list",
              focusResult.rawValue)
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement],
           let first = windows.first {
            minimize(first)
        } else {
            NSLog("[Dockimizer] Minimize: no windows found")
        }
    }

    private func minimize(_ window: AXUIElement) {
        let result = AXUIElementSetAttributeValue(
            window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        NSLog("[Dockimizer] Minimize: setAttributeValue(kAXMinimized) result=%d", result.rawValue)
        if result != .success {
            let r2 = AXUIElementPerformAction(window, "AXMinimize" as CFString)
            NSLog("[Dockimizer] Minimize: performAction fallback result=%d", r2.rawValue)
        }
    }

    private func isMinimized(_ window: AXUIElement) -> Bool {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window, kAXMinimizedAttribute as CFString, &ref) == .success else { return false }
        return (ref as? Bool) ?? false
    }
}
