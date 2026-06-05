import Cocoa
import CoreGraphics

// CGEvent.location uses Quartz coordinates: origin at UPPER-LEFT, Y increases DOWNWARD.
// NSScreen.frame uses AppKit coordinates: origin at LOWER-LEFT, Y increases UPWARD.
// This class works entirely in Quartz space to stay consistent with CGEvent.
final class DockGeometry {

    // Covers normal dock + magnified icons + auto-hide reveal strip at screen edge
    private let thickness: CGFloat = 100

    // point is in Quartz (CGEvent) coordinates
    func isInDockRegion(point: CGPoint) -> Bool {
        guard let bounds = quartzBoundsForDisplay(containing: point) else { return false }

        let orientation = UserDefaults(suiteName: "com.apple.dock")?
            .string(forKey: "orientation") ?? "bottom"

        switch orientation {
        case "left":  return point.x < bounds.minX + thickness
        case "right": return point.x > bounds.maxX - thickness
        // Bottom dock: large Quartz Y (near maxY of display bounds)
        default:      return point.y > bounds.maxY - thickness
        }
    }

    // Returns the Quartz-coordinate bounds of whichever display contains the point.
    private func quartzBoundsForDisplay(containing point: CGPoint) -> CGRect? {
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(point, 0, nil, &count)
        guard count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetDisplaysWithPoint(point, count, &ids, &count)
        guard let id = ids.first else { return nil }
        return CGDisplayBounds(id)
    }
}
