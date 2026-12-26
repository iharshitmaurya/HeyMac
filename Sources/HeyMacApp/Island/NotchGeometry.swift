//  Measurements and timings for the notch island. Numbers only: no windows, no views.

import AppKit
import CoreGraphics
import SwiftUI

/// Which outline the island uses on a given display.
enum NotchPanelStyle {
    /// Flush with the top edge, with concave ears blending into the menu bar.
    case notch
    /// Grows out of a Dynamic Island: a hardware capsule that floats just below the top edge.
    case island
    /// A floating capsule for Macs without a cutout.
    case pill
}

/// What the current display looks like: the cutout's real size, or a stand-in capsule.
struct NotchGeometry: Equatable {
    let style: NotchPanelStyle
    let closedSize: CGSize
    /// Dynamic Island only: how far its top sits below the screen's top edge.
    var topGap: CGFloat = 0
    /// Dynamic Island only: how far its centre is from the screen's.
    var centerOffset: CGFloat = 0

    static let pill = NotchGeometry(style: .pill, closedSize: IslandMetrics.pillClosedSize)

    /// The cutout's width is whatever the two menu-bar halves leave over. Right after wake that
    /// subtraction can come out implausibly small, so it is floored.
    private static let widthFloor: CGFloat = 200
    /// Notches span over 10% of the display's width and Dynamic Islands about 4%, at any resolution setting.
    private static let islandMaxWidthFraction: CGFloat = 0.07
    /// Used when only the menu-bar strip can be measured, which says nothing about the gap above the island.
    private static let islandFallbackTopGap: CGFloat = 8

    /// The plain values a measurement is made from.
    struct Reading {
        var screenSize: CGSize
        var topInset: CGFloat
        /// Widths of the menu-bar areas beside the cutout; nil if AppKit doesn't report them.
        var leftArea: CGFloat?
        var rightArea: CGFloat?
        var bezel: DisplayBezel
    }

    /// `lastGood` is an earlier trusted measurement of the same display. It stands in when this reading
    /// is one of the bad ones after wake, so a notch can't pass for an island or the other way round.
    /// `isTrusted` says whether the result may be used as `lastGood` later.
    static func measure(_ reading: Reading, lastGood: NotchGeometry? = nil) -> (geometry: NotchGeometry, isTrusted: Bool) {
        let screenWidth = reading.screenSize.width
        guard reading.topInset > 0 else { return (.pill, false) }

        if case .island(let rect) = reading.bezel {
            return (NotchGeometry(style: .island, closedSize: rect.size, topGap: rect.minY,
                                  centerOffset: rect.midX - screenWidth / 2), true)
        }

        let gap = screenWidth - (reading.leftArea ?? 0) - (reading.rightArea ?? 0)
        let notch = NotchGeometry(style: .notch, closedSize: CGSize(width: max(gap, widthFloor), height: reading.topInset))
        let hasBothAreas = reading.leftArea != nil && reading.rightArea != nil
        if hasBothAreas, gap > screenWidth * islandMaxWidthFraction { return (notch, true) }
        if let lastGood { return (lastGood, true) }

        // Narrow but still wider than tall: a capsule, unless the bezel already ruled that out.
        let islandHeight = reading.topInset - islandFallbackTopGap
        if hasBothAreas, reading.bezel == .unavailable, islandHeight > 0, gap >= islandHeight {
            let center = (reading.leftArea ?? 0) + gap / 2
            return (NotchGeometry(style: .island, closedSize: CGSize(width: gap, height: islandHeight),
                                  topGap: islandFallbackTopGap, centerOffset: center - screenWidth / 2), true)
        }
        return (notch, false)
    }

    /// Trusted measurements by display. Changing the resolution changes the key, since every size scales with it.
    @MainActor private static var lastGood: [String: NotchGeometry] = [:]

    @MainActor
    static func measure(_ screen: NSScreen) -> NotchGeometry {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let key = "\(number?.uint32Value ?? 0) \(screen.frame.size)"
        let reading = Reading(screenSize: screen.frame.size, topInset: screen.safeAreaInsets.top,
                              leftArea: screen.auxiliaryTopLeftArea?.width, rightArea: screen.auxiliaryTopRightArea?.width,
                              bezel: DisplayBezel.read(screen))
        let result = measure(reading, lastGood: lastGood[key])
        if result.isTrusted { lastGood[key] = result.geometry }
        return result.geometry
    }

    /// Prefer a display that has a cutout; otherwise the main one.
    @MainActor
    static var preferredScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    @MainActor
    static var current: NotchGeometry {
        preferredScreen.map { measure($0) } ?? .pill
    }
}

/// Sizes, radii and insets.
enum IslandMetrics {
    // Full-size island (the scan animation is square, so the panel leaves room around it).
    static let notchOpenSize = CGSize(width: 220, height: 200)
    static let pillClosedSize = CGSize(width: 80, height: 24)
    static let pillOpenSize = CGSize(width: 180, height: 180)

    static let closedTopRadius: CGFloat = 8
    static let closedBottomRadius: CGFloat = 12
    static let openTopRadius: CGFloat = 16
    static let openBottomRadius: CGFloat = 60
    static let pillOpenCornerRadius: CGFloat = 48

    /// The notch outline is `2 * topRadius` wider than its body, to make room for the ears.
    static func earAllowance(topRadius: CGFloat, style: NotchPanelStyle) -> CGFloat {
        style == .notch ? topRadius * 2 : 0
    }

    static let notchPadding = EdgeInsets(top: 26, leading: 40, bottom: 30, trailing: 40)
    static let pillPadding = EdgeInsets(top: 32, leading: 32, bottom: 32, trailing: 32)

    // Compact style: the island only widens, with a lock glyph on one side and a small clip on the other.
    /// Notch: body width is the cutout plus this much on each side (nothing may cover the cutout).
    static let compactFlank: CGFloat = 42
    /// The cutout's height is fixed, so this shows as extra black below it.
    static let compactHeightBump: CGFloat = 12
    static let compactTopRadius: CGFloat = 12
    static let compactBottomRadius: CGFloat = 22
    static let compactPillSize = CGSize(width: 150, height: 40)
    /// On a notch the ear already uses `topRadius` of this margin.
    static let compactEdgeInset: CGFloat = 4
    static let compactLockSize: CGFloat = 14
    static let compactNotchLockSize: CGFloat = 16
    static let compactClipWidth: CGFloat = 34
    static let compactNotchClipWidth: CGFloat = 40
    static let compactClipInset: CGFloat = 8
    static let compactClipTrailing: CGFloat = 4
    static let compactNotchClipInset: CGFloat = 11

    // Dynamic Island. Its size is measured, so everything here is relative to it.
    /// Full size: the clip is as wide as the island and sits below it, with this much black around it.
    static let islandSidePadding: CGFloat = 16
    static let islandClipGap: CGFloat = 2
    static let islandBottomPadding: CGFloat = 12
    static let islandOpenCornerRadius: CGFloat = 28
    /// Compact: each flank is a square as tall as the island, so its content is centred in the capsule's round end.
    static let islandLockSize: CGFloat = 13
    static let islandClipInset: CGFloat = 5

    static func islandPadding(closedSize: CGSize) -> EdgeInsets {
        EdgeInsets(top: closedSize.height + islandClipGap, leading: islandSidePadding,
                   bottom: islandBottomPadding, trailing: islandSidePadding)
    }

    static func islandOpenSize(closedSize: CGSize) -> CGSize {
        let padding = islandPadding(closedSize: closedSize)
        return CGSize(width: closedSize.width + padding.leading + padding.trailing,
                      height: closedSize.width + padding.top + padding.bottom) // the clip is square
    }

    static func islandCompactSize(closedSize: CGSize) -> CGSize {
        CGSize(width: closedSize.width + closedSize.height * 2, height: closedSize.height)
    }

    static let pillTopGap: CGFloat = 3
    /// Parked pill sits this far above the screen so its shadow stays hidden too.
    static let pillOffscreenSlack: CGFloat = 20

    /// Room around the shape for its shadow.
    static let shadowPadding: CGFloat = 24
    private static let widestCompactContent: CGFloat = 360

    /// One fixed window holds every style; it is moved, never resized.
    static var windowSize: CGSize {
        let width = max(notchOpenSize.width, pillOpenSize.width, widestCompactContent) + shadowPadding * 2
        let height = max(notchOpenSize.height + shadowPadding, pillOpenSize.height + shadowPadding + pillTopGap)
        return CGSize(width: width, height: height)
    }
}

/// Springs, delays and holds.
enum IslandMotion {
    static let openSpring = (response: 0.45, damping: 0.7)
    static let closeSpring = (response: 0.45, damping: 1.0)

    static let pillSlide = 0.25
    /// Pill: it slides in first and grows after this delay; on the way out it shrinks first and slides after.
    static let pillEnterDelay = 0.16
    static let pillExitDelay = 0.18
    /// Long enough for the closing spring to settle before the window is hidden.
    static let collapse = 0.7
    static let lockMorph = 0.4

    // The "breathing" pulse while scanning.
    static let pulseScale: CGFloat = 0.97
    static let pulseOpacity = 0.65
    static let pulseHalfCycle = 0.4
    static let pulseHold = 0.05
    static let pulseSettle = 0.2
    /// Wait for the panel to finish opening before breathing.
    static let pulseStartDelay = 0.6

    /// A scan can never leave the island open forever; the engine gives up after 30 s.
    static let scanTimeout = 40.0

    static let successHold = 1.7
    /// Short on purpose: one attempt is allowed, so there's no retry to wait for.
    static let failureHold = 2.5
}
