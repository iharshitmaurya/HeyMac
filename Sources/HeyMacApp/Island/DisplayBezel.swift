import AppKit

/// Finds a Dynamic Island: a cutout that floats below the top edge instead of joining it.
///
/// Public API only describes the menu-bar strip on either side of a cutout, never the
/// cutout's own top edge. The private `-[NSScreen bezelPath]` does: its first subpath is
/// the display's outline, and a detached cutout follows as a subpath of its own.
///
/// This is not a supported API, so it can change or disappear in any release. It is only
/// called if the screen responds to it, and anything unexpected reads as `.unavailable`,
/// which leaves `NotchGeometry` to work from the public measurements.
enum DisplayBezel: Equatable {
    case unavailable
    /// The outline was readable and has no detached cutout.
    case noIsland
    /// Relative to the display's top-left corner, y down.
    case island(CGRect)

    @MainActor
    static func read(_ screen: NSScreen) -> DisplayBezel {
        let selector = NSSelectorFromString("bezelPath")
        guard screen.responds(to: selector),
              let path = screen.perform(selector)?.takeUnretainedValue() as? NSBezierPath
        else { return .unavailable }
        return find(in: subpathBounds(of: path), screenSize: screen.frame.size, inset: screen.safeAreaInsets.top)
    }

    /// Everything is measured from the outline, so it doesn't matter whether the path uses
    /// the screen's own coordinates or global ones.
    static func find(in subpaths: [CGRect], screenSize: CGSize, inset: CGFloat) -> DisplayBezel {
        guard let outline = subpaths.first,
              abs(outline.width - screenSize.width) <= 2, abs(outline.height - screenSize.height) <= 2
        else { return .unavailable }

        for cutout in subpaths.dropFirst() {
            // Half points are whole pixels at 2x; the path itself is off by tiny fractions.
            let rect = CGRect(x: roundToHalf(cutout.minX - outline.minX), y: roundToHalf(outline.maxY - cutout.maxY),
                              width: roundToHalf(cutout.width), height: roundToHalf(cutout.height))
            if rect.minY >= 1, rect.maxY <= inset + 1,
               rect.height >= inset / 2, rect.width >= rect.height, rect.width <= screenSize.width / 4,
               rect.minX > 0, rect.maxX < screenSize.width {
                return .island(rect)
            }
        }
        return .noIsland
    }

    /// The curves' extremes are on-curve points, so the points alone give the exact bounds.
    static func subpathBounds(of path: NSBezierPath) -> [CGRect] {
        var bounds: [CGRect] = []
        var points = [NSPoint](repeating: .zero, count: 3)
        for index in 0..<path.elementCount {
            let count: Int
            switch path.element(at: index, associatedPoints: &points) {
            case .moveTo:
                bounds.append(CGRect(origin: points[0], size: .zero))
                continue
            case .lineTo: count = 1
            case .quadraticCurveTo: count = 2
            case .cubicCurveTo: count = 3
            default: continue // closePath
            }
            guard let last = bounds.indices.last else { continue }
            for point in points.prefix(count) {
                bounds[last] = bounds[last].union(CGRect(origin: point, size: .zero))
            }
        }
        return bounds
    }

    private static func roundToHalf(_ value: CGFloat) -> CGFloat { (value * 2).rounded() / 2 }
}
