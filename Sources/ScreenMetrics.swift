//
//  ScreenMetrics.swift
//
//  Everything that depends on the physical display: how big the real notch is,
//  which screen we should be drawing on, and a stable identifier for a screen
//  so state survives display reconfiguration.
//

import AppKit

// MARK: - Panel layout tokens

/// Spacing for the expanded panel, in one place so a breathing-room change is
/// a number here rather than a hunt through three panel views.
///
/// Every expanded layout — the dormant race panel, the live timing panel and
/// the finished-session panel — reads these. Change one value and all three
/// move together.
enum PanelLayout {
    /// Inset from the island's left and right edges. The whole panel sits
    /// inside this, so it is what stops content touching the rounded sides.
    static let horizontalPadding: CGFloat = 20

    /// Gap below the last table row.
    static let bottomPadding: CGFloat = 14

    /// Extra clearance under the hardware notch, on top of the notch's own
    /// height, so the first row is not pressed against the cutout.
    static let topClearance: CGFloat = 6

    /// Gap between the timing table and the circuit column.
    static let columnGap: CGFloat = 26

    /// Width of the circuit / clock column on the right.
    static let sideColumnWidth: CGFloat = 96
}

// MARK: - Terminal screen layout

/// Geometry for the expanded terminal screen, from the Figma frames
/// (Bermuda-DPT `1036:5124` standings, `1037:5310` eliminations).
///
/// The column widths and the gap are the load-bearing part: the header chips
/// and every data row are laid out from the same array, so the grid cannot
/// drift out of alignment with its own header. Everything else — the panel
/// width, the panel height — is *derived* from them, so widening a column
/// widens the island rather than quietly clipping SEC 3 off the right edge.
enum TerminalLayout {

    // MARK: Scale
    //
    // The Figma frame is authored at 0.8138 of a 12/16/24pt ramp, which is why
    // every raw number below is an odd decimal. This is a SECOND, deliberate
    // reduction on top of that: at 1.0 the open island is 610x381, which is a
    // lot of screen for a glanceable HUD.
    //
    // Applied here rather than as a `.scaleEffect` on the finished panel, so
    // the type is rasterized at its real size instead of being rendered at
    // 9.765 and transformed down — a transform softens stems and kills the
    // hinting that keeps 8pt monospaced digits crisp.
    //
    // Uniform, so every fit ratio established at 1.0 survives: if `POS` fitted
    // its chip before, it fits now. Do not scale individual tokens.
    //
    // The floor is roughly 0.8. Below that the footer and the LIVE badge drop
    // under 6.5pt, and the muted `#96b6cb` columns on near-black stop being
    // readable at a glance — that pairing is the design's lowest contrast and
    // is what fails first.
    static let scale: CGFloat = 0.85

    /// One Figma dimension, scaled.
    static func s(_ figma: CGFloat) -> CGFloat { figma * scale }

    // MARK: Columns

    /// POS · DRIVER · TEAM · GAP · SEC 1 · SEC 2 · SEC 3, in Figma widths.
    ///
    /// The first column is 29 rather than the frame's 26.041. That column's
    /// header is a chip, and a chip is `chipPaddingH` either side of its
    /// label: `POS` and `ELI` are three glyphs at 0.6em of the row size, so
    /// the content box needs 27.35 at 1.0 and Figma's own 26.041 overflows
    /// it. Figma draws the overflow; SwiftUI truncated it and the header read
    /// `P…`.
    static let columns: [CGFloat] = [29, 81.377, 81.377, 58.592, 52.081, 52.081, 52.081]
        .map(s)

    /// Gap between columns.
    static let columnGap = s(13.02)

    /// Width the seven columns and their six gaps actually occupy.
    static let gridWidth: CGFloat =
        columns.reduce(0, +) + columnGap * CGFloat(columns.count - 1)

    // MARK: Screen

    /// Inset from the island's edge to the grid. The Figma frame nests a
    /// 520pt bezel inside a 608pt island and then pads it 19.531 further;
    /// since the bezel and the island are the same black, the two insets
    /// collapse into this one number.
    static let horizontalPadding = s(63)

    /// Vertical rhythm between the header, the rules, the grid and the footer.
    static let sectionGap = s(13.02)

    /// Gap between the grid's header row, its rule and the standings.
    static let gridInnerGap = s(1.628)

    /// Padding inside a chip — header cells, POLE, session-best sectors.
    static let chipPaddingH = s(4.883)
    static let chipPaddingV = s(1.628)
    static let chipRadius = s(1.628)

    /// Hairline weight of the dotted rules, and their on/off pattern.
    static let ruleHeight = s(0.814)
    static let ruleDash: [CGFloat] = [2, 3].map(s)

    // MARK: Rows

    /// Vertical padding on the header row, above and below its chips.
    static let headerRowPadding = s(4.883)

    /// Gap between the header rule and the first standings row.
    static let listTopPadding = s(6.51)

    /// Gap between standings rows.
    static let rowGap = s(4.883)

    /// Height of one standings row.
    ///
    /// Fixed, where Figma lets it grow: a row containing a chip is 22.77 tall
    /// and a row without one is 19.51, so under auto-layout the whole table
    /// shifts every time a purple sector appears or a driver loses a
    /// session-best. Live timing does that several times a minute. Pinning
    /// every row to the taller value costs ~16pt of panel height and buys a
    /// table that never jumps under the reader.
    static let rowHeight = s(22.765)

    /// How many rows the table shows.
    static let visibleRows = 7

    // MARK: Type

    static let rowSize = s(9.765)
    static let titleSize = s(13.02)
    static let badgeSize = s(8.138)
    static let statusSize = s(8.951)
    static let statusBadgeSize = s(7.245)
    static let footerSize = s(8.138)

    /// Laid-out heights of the single-line bands, from the Figma frame.
    static let headerHeight = s(17)
    static let footerHeight = s(11)
    static let chipHeight = s(16.255)

    /// Gap between the circuit name and its session badge.
    static let titleGap = s(9.765)

    /// Gap between the status label and its value.
    static let statusGap = s(6.51)

    // MARK: Status band

    /// Height of the band holding the F1 mark and the LIVE badge.
    ///
    /// That band sits *beside* the hardware cutout, not below it: the island
    /// is wider than the notch by a long way, so there is over 100pt of ear
    /// either side at that height even at this scale. Placing it there is
    /// what keeps the panel to the Figma's proportions rather than pushing
    /// everything down by the height of the notch.
    static let bandHeight = s(24)

    /// Width of the F1 mark. 16:9, matching the asset.
    static let markWidth = s(42.667)

    /// Space above the band.
    static let bandTopPadding = s(19)

    /// Space between the band and the screen header. Combined with the two
    /// above, this is what puts the header clear of the cutout: ~47pt at this
    /// scale, against a ~32-37pt notch.
    static let bandBottomPadding = s(12.22)

    /// Gap below the footer.
    static let bottomPadding = s(19.531)

    /// The LIVE / FINISHED badge.
    static let statusBadgePaddingH = s(5.796)
    static let statusBadgePaddingV = s(2.898)
    static let statusBadgeRadius = s(2.898)
    static let statusBadgeBorder = s(0.725)

    // MARK: Derived panel size

    static let panelWidth: CGFloat = gridWidth + horizontalPadding * 2

    /// Everything between the top of the header row and the baseline of the
    /// footer, summed rather than measured so a token change moves the panel
    /// with it.
    private static let screenHeight: CGFloat = {
        let gridHeader = chipHeight + headerRowPadding * 2
        let list = listTopPadding
            + rowHeight * CGFloat(visibleRows)
            + rowGap * CGFloat(visibleRows - 1)

        // header │ gap │ rule │ gap │ [grid header │ inner │ rule │ inner │
        // list] │ gap │ rule │ gap │ footer
        return headerHeight + sectionGap + ruleHeight + sectionGap
            + gridHeader + gridInnerGap + ruleHeight + gridInnerGap + list
            + sectionGap + ruleHeight + sectionGap + footerHeight
    }()

    static let panelHeight: CGFloat =
        bandTopPadding + bandHeight + bandBottomPadding + screenHeight + bottomPadding
}

// MARK: - Fixed canvas size

/// The window never resizes. It is a fixed, transparent canvas large enough to
/// contain the notch in its most expanded state; the SwiftUI content animates
/// its own frame inside it.
///
/// Animating the NSWindow frame instead would cost you the spring curve and
/// introduce visible tearing at the screen edge. Do not do it.
enum NotchMetrics {
    /// Size of the host window. Must exceed `openSize` in both dimensions with
    /// room to spare for shadows and gesture overshoot.
    ///
    /// Grown with the terminal panel: at 700x320 the 608x382 open state was
    /// taller than its own canvas, so the footer rule and the bottom corners
    /// were clipped by the window rather than by the notch shape.
    static let windowSize = CGSize(width: 780, height: 480)

    /// Size of the notch content when expanded.
    ///
    /// Sized to the terminal screen (`TerminalLayout`), which is the widest
    /// and tallest thing the island shows: seven columns of timing data at
    /// their Figma widths, seven rows, and the logo/status band beside the
    /// hardware cutout. `RacePanel` is narrower than this and simply sits
    /// inside it.
    ///
    /// Derived rather than typed so a column-width change cannot silently
    /// clip the last sector column — see `TerminalLayout.panelWidth`.
    static let openSize = CGSize(
        width: TerminalLayout.panelWidth,
        height: TerminalLayout.panelHeight
    )

    /// Size of the notch content when expanded onto something that is NOT the
    /// terminal screen: the dormant race panel, and the sign-in form.
    ///
    /// The island is one surface, so growing it for the timing grid grows it
    /// for everything — and `RacePanel` is a header, a circuit trace and three
    /// standings rows, which at 608x382 floats in about 190pt of void. The
    /// expanded size is therefore a function of phase, exactly as the
    /// collapsed size already is (`NotchViewModel.collapsedSize`): the notch
    /// is as big as what it has to say.
    static let dormantOpenSize = CGSize(width: 520, height: 190)

    /// Fallback closed size on Macs with no physical notch (external displays,
    /// pre-2021 hardware). Roughly matches a 14" MacBook Pro notch.
    static let fallbackClosedSize = CGSize(width: 185, height: 32)

    /// How far the collapsed pill grows on each side while a session is live.
    ///
    /// Nothing can be drawn over the physical notch, so live content has to
    /// live in the strips either side of it. At rest those strips are zero
    /// wide; this is what makes room for the phase badge on the left and the
    /// clock and bubble on the right.
    static let liveEarWidth: CGFloat = 78

    /// Corner radii for each state. The concave top radius grows a little when
    /// open so the flare into the screen edge stays proportional.
    static let closedRadii = (top: CGFloat(6), bottom: CGFloat(14))
    static let openRadii = (top: CGFloat(12), bottom: CGFloat(24))
}

// MARK: - Screen identification

extension NSScreen {

    /// A stable identifier that survives sleep, reconnection and reordering.
    /// `NSScreen` instances themselves are recreated on reconfiguration, so
    /// never key state off the object.
    var displayUUID: String? {
        guard let number = deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")
        ] as? NSNumber else { return nil }

        let displayID = CGDirectDisplayID(number.uint32Value)
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID) else { return nil }

        return CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String
    }

    static func screen(withUUID uuid: String?) -> NSScreen? {
        guard let uuid else { return nil }
        return screens.first { $0.displayUUID == uuid }
    }

    /// True when the display has a hardware notch.
    var hasPhysicalNotch: Bool {
        safeAreaInsets.top > 0
    }

    /// Measured size of the physical notch.
    ///
    /// The reliable way to get the *width* is to subtract the two auxiliary
    /// top areas (the usable menu bar strips either side of the notch) from the
    /// full screen width. `safeAreaInsets.top` gives the height.
    ///
    /// Returns `NotchMetrics.fallbackClosedSize` on displays without a notch,
    /// so the app still renders a sensible pill on external monitors.
    var notchSize: CGSize {
        guard hasPhysicalNotch,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea
        else {
            return NotchMetrics.fallbackClosedSize
        }

        let width = frame.width - left.width - right.width
        guard width > 0 else { return NotchMetrics.fallbackClosedSize }

        return CGSize(width: width, height: safeAreaInsets.top)
    }
}

/// Closed size for a given screen, by UUID. Falls back to the main screen.
func closedNotchSize(screenUUID: String? = nil) -> CGSize {
    let screen = NSScreen.screen(withUUID: screenUUID) ?? NSScreen.main
    return screen?.notchSize ?? NotchMetrics.fallbackClosedSize
}
