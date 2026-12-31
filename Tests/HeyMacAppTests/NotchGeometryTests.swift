import AppKit
import Testing
@testable import HeyMacApp

struct NotchGeometryTests {
    private let screen = CGSize(width: 1512, height: 993)
    private let islandRect = CGRect(x: 726.5, y: 8, width: 59, height: 32)
    private let island = NotchGeometry(style: .island, closedSize: CGSize(width: 59, height: 32), topGap: 8)

    /// A cutout centred on a 1512pt-wide display, as the public API reports it.
    private func reading(gap: CGFloat?, inset: CGFloat, bezel: DisplayBezel = .unavailable) -> NotchGeometry.Reading {
        let area = gap.map { (screen.width - $0) / 2 }
        return .init(screenSize: screen, topInset: inset, leftArea: area, rightArea: area, bezel: bezel)
    }

    @Test func dynamicIslandUsesTheBezelRect() {
        let result = NotchGeometry.measure(reading(gap: 59, inset: 40, bezel: .island(islandRect)))
        #expect(result.geometry == island)
        #expect(result.isTrusted)
    }

    @Test func dynamicIslandIsMeasuredWithoutTheBezel() {
        #expect(NotchGeometry.measure(reading(gap: 59, inset: 40)).geometry == island)
    }

    @Test func offCentreIslandKeepsItsCentre() {
        let bezel = DisplayBezel.island(islandRect.offsetBy(dx: 10, dy: 0))
        #expect(NotchGeometry.measure(reading(gap: 59, inset: 40, bezel: bezel)).geometry.centerOffset == 10)
        var offCentre = reading(gap: 59, inset: 40)
        offCentre.leftArea = 736.5
        offCentre.rightArea = 716.5
        #expect(NotchGeometry.measure(offCentre).geometry.centerOffset == 10)
    }

    @Test(arguments: [(185, 32), (200, 38), (220, 38)] as [(CGFloat, CGFloat)], [DisplayBezel.unavailable, .noIsland])
    func notchKeepsItsFlooredWidth(cutout: (gap: CGFloat, inset: CGFloat), bezel: DisplayBezel) {
        let result = NotchGeometry.measure(reading(gap: cutout.gap, inset: cutout.inset, bezel: bezel))
        #expect(result.geometry == NotchGeometry(style: .notch,
                                                 closedSize: CGSize(width: max(cutout.gap, 200), height: cutout.inset)))
        #expect(result.isTrusted)
    }

    @Test func noCutoutIsAPill() {
        #expect(NotchGeometry.measure(reading(gap: nil, inset: 0)).geometry == .pill)
        #expect(NotchGeometry.measure(reading(gap: nil, inset: 0, bezel: .noIsland)).geometry.style == .pill)
    }

    @Test(arguments: [nil, 0, 20, 59] as [CGFloat?])
    func badReadingAfterWakeKeepsTheLastGoodNotch(gap: CGFloat?) {
        let good = NotchGeometry.measure(reading(gap: 220, inset: 38)).geometry
        #expect(NotchGeometry.measure(reading(gap: gap, inset: 38), lastGood: good).geometry == good)
    }

    @Test(arguments: [nil, 0, 20] as [CGFloat?])
    func badReadingAfterWakeKeepsTheLastGoodIsland(gap: CGFloat?) {
        #expect(NotchGeometry.measure(reading(gap: gap, inset: 40), lastGood: island).geometry == island)
        #expect(NotchGeometry.measure(reading(gap: gap, inset: 40, bezel: .island(islandRect))).geometry == island)
    }

    @Test func firstBadReadingFallsBackToTheFlooredNotchAndIsNotRemembered() {
        let result = NotchGeometry.measure(reading(gap: 0, inset: 38))
        #expect(result.geometry == NotchGeometry(style: .notch, closedSize: CGSize(width: 200, height: 38)))
        #expect(!result.isTrusted)
        // A readable bezel with no island in it rules one out, however narrow the gap looks.
        #expect(NotchGeometry.measure(reading(gap: 59, inset: 38, bezel: .noIsland)).geometry.style == .notch)
    }

    @Test func aGoodNotchReadingReplacesAWrongIsland() {
        #expect(NotchGeometry.measure(reading(gap: 185, inset: 38), lastGood: island).geometry.style == .notch)
    }

    // MARK: - Bezel path

    private func bezelPath(origin: CGPoint = .zero, island: CGRect?) -> NSBezierPath {
        let path = NSBezierPath(roundedRect: CGRect(origin: origin, size: screen), xRadius: 40, yRadius: 40)
        if let island {
            path.append(NSBezierPath(roundedRect: island.offsetBy(dx: origin.x, dy: origin.y), xRadius: 16, yRadius: 16))
        }
        return path
    }

    private func find(_ path: NSBezierPath) -> DisplayBezel {
        DisplayBezel.find(in: DisplayBezel.subpathBounds(of: path), screenSize: screen, inset: 40)
    }

    @Test(arguments: [CGPoint.zero, CGPoint(x: -1512, y: 300)])
    func bezelIslandIsFoundInScreenOrGlobalCoordinates(origin: CGPoint) {
        let rect = CGRect(x: 726.4994, y: 953.0004, width: 58.9996, height: 31.9993) // y up, as AppKit reports it
        #expect(find(bezelPath(origin: origin, island: rect)) == .island(islandRect))
    }

    @Test func implausibleBezelsAreRejected() {
        #expect(find(NSBezierPath()) == .unavailable)
        #expect(find(NSBezierPath(rect: CGRect(x: 0, y: 0, width: 800, height: 600))) == .unavailable)
        #expect(find(bezelPath(island: nil)) == .noIsland)
        // Touches the top edge, so it's a notch.
        #expect(find(bezelPath(island: CGRect(x: 656, y: 955, width: 200, height: 38))) == .noIsland)
        // Reaches below the menu bar.
        #expect(find(bezelPath(island: CGRect(x: 726.5, y: 800, width: 59, height: 32))) == .noIsland)
    }

    // MARK: - Sizes

    @Test func islandSizesFollowTheHardware() {
        let closed = island.closedSize
        #expect(IslandMetrics.islandCompactSize(closedSize: closed) == CGSize(width: 123, height: 32))
        let open = IslandMetrics.islandOpenSize(closedSize: closed)
        let padding = IslandMetrics.islandPadding(closedSize: closed)
        #expect(open.width - padding.leading - padding.trailing == closed.width) // clip as wide as the island
        #expect(padding.top >= closed.height) // and entirely below it
    }
}
