import Cocoa
import ApplicationServices

// Traverses the Dock process's Accessibility tree to identify which app icon
// is under a given screen point, returning that app's bundle identifier.
//
// DockGeometry is only a coarse pre-filter: its strip also covers window content
// when the Dock is auto-hidden or smaller than the strip. The click must therefore
// match the icon's live frame on both axes, or clicking the bottom of a window
// would minimize it.
//
// Coordinate note: AX positions and CGEvent.location both use Quartz coordinates
// (top-left origin, Y increases downward), so no conversion is needed.
final class DockAXHitTest {

    func bundleID(at point: CGPoint) -> String? {
        guard let dockApp = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock").first
        else {
            NSLog("[Dockimizer] AX: Dock process not found")
            return nil
        }

        let dockAX = AXUIElementCreateApplication(dockApp.processIdentifier)

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dockAX, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let topChildren = childrenRef as? [AXUIElement] else {
            NSLog("[Dockimizer] AX: dock has no children")
            return nil
        }

        let orientation = dockOrientation()

        for listEl in topChildren {
            var roleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(listEl, kAXRoleAttribute as CFString, &roleRef) == .success,
                  (roleRef as? String) == "AXList" else { continue }

            var itemsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(listEl, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                  let items = itemsRef as? [AXUIElement] else { continue }

            for item in items {
                guard let frame = axFrame(of: item),
                      Self.iconContains(frame: frame, point: point, orientation: orientation),
                      let id = bundleIDFromElement(item)
                else { continue }

                NSLog("[Dockimizer] AX hit: %@ at frame(%.1f,%.1f,%.1f,%.1f)",
                      id, frame.minX, frame.minY, frame.width, frame.height)
                return id
            }
        }

        NSLog("[Dockimizer] AX: no dock item matched (%.1f, %.1f)", point.x, point.y)
        return nil
    }

    // Along the dock, allow a little slack for sub-pixel and magnification edges.
    // Across it, extend the icon only outward, over the gap to the screen edge, where
    // the Dock also accepts clicks. Never extend inward: that is window content.
    static func iconContains(frame: CGRect, point: CGPoint, orientation: String) -> Bool {
        let padding: CGFloat = 4
        let edgeGap: CGFloat = 24
        let alongX = point.x >= frame.minX - padding && point.x <= frame.maxX + padding
        let alongY = point.y >= frame.minY - padding && point.y <= frame.maxY + padding
        switch orientation {
        case "left":
            return alongY && point.x >= frame.minX - edgeGap && point.x <= frame.maxX
        case "right":
            return alongY && point.x >= frame.minX && point.x <= frame.maxX + edgeGap
        default:  // bottom
            return alongX && point.y >= frame.minY && point.y <= frame.maxY + edgeGap
        }
    }

    private func axFrame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
            AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
            let pv = posRef, let sv = sizeRef,
            CFGetTypeID(pv) == AXValueGetTypeID(),
            CFGetTypeID(sv) == AXValueGetTypeID()
        else { return nil }

        var pos = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &pos),
              AXValueGetValue(sv as! AXValue, .cgSize, &size) else { return nil }

        return CGRect(origin: pos, size: size)
    }

    private func dockOrientation() -> String {
        UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") ?? "bottom"
    }

    private func bundleIDFromElement(_ element: AXUIElement) -> String? {
        var urlRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &urlRef) == .success,
              let val = urlRef else { return nil }

        // kAXURLAttribute can return NSURL or String depending on macOS version
        let url: URL?
        if let nsurl = val as? NSURL {
            url = nsurl as URL
        } else if let str = val as? String {
            url = URL(string: str)
        } else {
            url = nil
        }

        guard let appURL = url else { return nil }
        return Bundle(url: appURL)?.bundleIdentifier
    }
}
