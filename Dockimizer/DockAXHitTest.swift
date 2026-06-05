import Cocoa
import ApplicationServices

// Traverses the Dock process's Accessibility tree to identify which app icon
// is under a given screen point, returning that app's bundle identifier.
//
// DockGeometry already confirmed the click is inside the dock region, so
// hit-testing here only needs to match by the dock's primary axis (X for a
// horizontal/bottom dock, Y for a left/right vertical dock). The Y gap between
// the screen edge and the icon bounding boxes makes 2D hit-testing unreliable.
//
// Coordinate note: AX position attributes use top-left origin;
// CGEvent.location uses bottom-left (AppKit) origin. axFrame() handles the flip.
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
                      primaryAxisContains(frame: frame, point: point, orientation: orientation),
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

    // DockGeometry already confirmed we're in the dock region, so just check
    // the relevant axis to identify which icon was clicked.
    private func primaryAxisContains(frame: CGRect, point: CGPoint, orientation: String) -> Bool {
        let padding: CGFloat = 4  // handle sub-pixel and magnification edges
        switch orientation {
        case "left", "right":
            return point.y >= frame.minY - padding && point.y <= frame.maxY + padding
        default:  // bottom
            return point.x >= frame.minX - padding && point.x <= frame.maxX + padding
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

        // AX top-left origin → AppKit/CGEvent bottom-left origin
        let screenH = NSScreen.main?.frame.height ?? 0
        return CGRect(x: pos.x, y: screenH - pos.y - size.height,
                      width: size.width, height: size.height)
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
