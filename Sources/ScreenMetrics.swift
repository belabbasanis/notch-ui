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
    // TWO scales, deliberately decoupled.
    //
    // `scale` shrinks the box — padding, gaps, radii, row heights, the status
    // band. `typeScale` sizes the text. They used to be one number, which made
    // the panel smaller by making the text smaller with it; at 0.85 the rows
    // landed at 8.3pt and the footer at 6.9pt, which is where a monospaced
    // timing sheet stops being glanceable.
    //
    // Decoupling them is only safe because `columns` below is derived from the
    // content each column must hold at the current `rowSize`, rather than from
    // Figma's proportions. Every fit ratio is recomputed instead of assumed,
    // so raising `typeScale` widens the columns rather than truncating them.
    //
    // Applied at layout, never as a `.scaleEffect` on the finished panel: a
    // transform renders type at its nominal size and shrinks it, which softens
    // stems and discards the hinting that keeps small monospaced digits crisp.
    static let scale: CGFloat = 0.85

    /// Type stays at the Figma frame's own size (Bermuda-DPT `1040:21594`).
    static let typeScale: CGFloat = 1.0

    /// One Figma *geometry* dimension, scaled.
    static func s(_ figma: CGFloat) -> CGFloat { figma * scale }

    /// One Figma *type* dimension, scaled.
    static func t(_ figma: CGFloat) -> CGFloat { figma * typeScale }

    // MARK: Type

    static let rowSize = t(9.765)
    static let badgeSize = t(8.138)
    static let footerSize = t(8.138)

    /// JetBrains Mono's advance width, measured from the bundled face: exactly
    /// 0.600 em at every size. The column derivation below depends on the font
    /// being monospaced — if the face ever changes, re-measure.
    static let monoAdvance: CGFloat = 0.600

    /// Width of `count` glyphs at the row size.
    static func glyphs(_ count: Int) -> CGFloat {
        CGFloat(count) * rowSize * monoAdvance
    }

    // MARK: Screen

    /// Padding inside a chip — header cells, POLE, session-best sectors.
    static let chipPaddingH = s(4.883)
    static let chipPaddingV = s(1.628)
    /// `1043:3738` squares the chips off — POLE has no radius at all and the
    /// sector chip has 1. At this size the two are indistinguishable, so both
    /// use 1.
    static let chipRadius: CGFloat = 1

    /// Gap between columns.
    static let columnGap = s(13.02)

    /// Inset from the island's edge to the grid.
    ///
    /// Derived from the fixed island width, so the grid is centred and can
    /// never be clipped: widen a column and this tightens instead. The floor
    /// keeps a minimum gutter if the columns ever grow past the island.
    static var horizontalPadding: CGFloat {
        max(s(12), (NotchMetrics.openSize.width - gridWidth) / 2)
    }

    /// Vertical rhythm between the header, the rules, the grid and the footer.
    static let sectionGap = s(13.02)

    /// Gap between the grid's header row, its rule and the standings.
    static let gridInnerGap = s(1.628)

    /// Hairline weight of the dotted rules, and their on/off pattern.
    static let ruleHeight = s(0.814)
    static let ruleDash: [CGFloat] = [2, 3].map(s)

    // MARK: Columns
    //
    // DERIVED, not proportional. Figma sizes these by eye — 81.377 for DRIVER
    // and TEAM alike — which left DRIVER 19pt wider than its longest surname
    // while POS could not fit its own three-letter header. Each column here is
    // sized to the widest thing it will ever hold, plus one shared breathing
    // allowance, so the whole table tightens or loosens with the type size
    // instead of drifting out of alignment with it.

    /// Slack added to every column so glyphs never touch the next gap.
    static let columnBreathing = s(3.3)

    /// Widest content per column: (glyph count, whether it sits in a chip).
    /// Worst cases, in order — `POS`/`ELI`; `VERSTAPPEN`/`HULKENBERG`;
    /// `ASTON MARTIN`/`RACING BULLS` (the 12-char cap in
    /// `String.shortTeamName`); `+22.708`; `21.082` in a chip.
    private static let columnContent: [(chars: Int, chip: Bool)] = [
        (3, true), (10, false), (12, false), (7, false), (6, true), (6, true), (6, true),
    ]

    /// Header labels also have to fit, and they are always chips.
    private static let columnHeaders: [Int] = [3, 6, 4, 3, 5, 5, 5]

    static let columns: [CGFloat] = zip(columnContent, columnHeaders).map { content, header in
        let data = glyphs(content.chars) + (content.chip ? chipPaddingH * 2 : 0)
        let head = glyphs(header) + chipPaddingH * 2
        return max(data, head) + columnBreathing
    }

    /// Width the seven columns and their six gaps actually occupy.
    static let gridWidth: CGFloat =
        columns.reduce(0, +) + columnGap * CGFloat(columns.count - 1)

    // MARK: Rows

    /// Vertical padding on the header row, above and below its chips.
    static let headerRowPadding = s(4.883)

    /// Gap between the header rule and the first standings row.
    static let listTopPadding = s(6.51)

    /// Gap between standings rows.
    static let rowGap = s(4.883)

    /// Laid-out height of one line of type, and of a chip wrapping it.
    static let lineHeight = t(13)
    static let chipHeight = lineHeight + chipPaddingV * 2

    /// Height of one standings row.
    ///
    /// Pinned to the chip height plus the row's own padding, where Figma lets
    /// it grow: a row containing a chip is taller than one without, so under
    /// auto-layout the whole table shifts every time a purple sector appears
    /// or a driver loses a session-best. Live timing does that several times a
    /// minute.
    static let rowHeight = chipHeight + s(3.255) * 2

    /// How many rows the table shows.
    ///
    /// Derived from what is left of the fixed island height once the header
    /// block, the grid header, the footer and the paddings have taken their
    /// share — so the list fills the panel exactly instead of overflowing it.
    /// Figma `1040:21594` draws five; at 472×256 four fit, and the clamp
    /// keeps at least three on a display with a very tall cutout.
    static var visibleRows: Int {
        let unit = rowHeight + rowGap
        let fits = Int(((listBudget + rowGap) / unit).rounded(.down))
        return max(3, min(5, fits))
    }

    /// Vertical space available to the standings list itself.
    private static var listBudget: CGFloat {
        NotchMetrics.openSize.height
            - headerBlockHeight
            - gridHeaderHeight
            - gridInnerGap
            - listTopPadding
            - footerGap
            - footerHeight
            - bottomPadding
    }

    // MARK: Status band

    static let bottomPadding = s(10)




    static let footerHeight = s(11)

    // MARK: Depth
    //
    // Two atmospheric layers from Figma `1040:21594`, both clipped to the
    // island: a scrim that darkens the strip around the hardware cutout, and a
    // halo that lifts the panel's lower half.

    /// Height of the top scrim. Black at 0.6 against the top edge, clear by
    /// the bottom of the band.
    static let scrimHeight = s(19)
    static let scrimOpacity: Double = 0.6

    /// The halo, from the frame's `Ellipse 2`: a 428.5-radius circle filled
    /// `#42424a` at 65% under a 200 Gaussian blur, centred 654.5 below the
    /// island's top edge.
    ///
    /// Rebuilt as a radial gradient rather than an actual blurred circle — a
    /// live 200pt blur would cost a full-surface offscreen pass on every frame
    /// of the open/close morph.
    ///
    /// The stops below are the Gaussian itself, sampled: at distance `r` from
    /// the centre a blurred disc has alpha `0.65 * phi((428.5 - r) / 200)`.
    /// A plain two-stop linear ramp was tried first and undershot — it gave a
    /// 6.5%-to-35.5% lift across the panel where the real curve gives
    /// 8.4%-to-45.3%, so the bottom never lifted as far as the frame does.
    private static let haloScale: CGFloat = 519.3 / 608

    /// Distance from the island's top edge to the circle's centre.
    static let haloCenterY = 654.5 * haloScale

    /// Outer extent. Beyond this the Gaussian is under 0.2% and invisible.
    static let haloRadius = 1000 * haloScale

    /// `(fraction of haloRadius, alpha)`, sampled every 200 design units.
    static let haloStops: [(location: CGFloat, opacity: Double)] = [
        (0.0, 0.640), (0.2, 0.567), (0.4, 0.361),
        (0.6, 0.127), (0.8, 0.020), (1.0, 0.001),
    ]

    // MARK: Derived panel size

    /// Height of the grid's column-header row — a chip plus its vertical
    /// padding. The chart's sector bar is pinned to this so both views put
    /// their heading on the same line.
    static let gridHeaderHeight: CGFloat = chipHeight + headerRowPadding * 2

    /// Height of the standings list. The chart plots into exactly this, so
    /// rotating between table and chart moves nothing.
    static var listHeight: CGFloat { listTopPadding + plotHeight }

    /// The list minus its top padding — the space the rows themselves occupy,
    /// and therefore the space the chart plots into. The chart applies
    /// `listTopPadding` separately, exactly as `standings` does, so framing it
    /// to `listHeight` would count that padding twice and push every rule
    /// below it out of alignment with the table.
    static var plotHeight: CGFloat {
        rowHeight * CGFloat(visibleRows) + rowGap * CGFloat(visibleRows - 1)
    }

    /// Width of the POS + DRIVER + TEAM columns and the gaps between them —
    /// where the chart's legend sits.
    static let identityBlockWidth: CGFloat =
        columns[0] + columns[1] + columns[2] + columnGap * 2

    /// Stroke weight for the chart's traces. Solid — the Figma frame draws
    /// them as 4pt dashes, but at this size a dashed curve reads as noise on
    /// top of data that is already spiky.
    static let traceWidth = s(1.8)

    /// How far rows fade at the top of the scrolling list. About one row —
    /// enough that a row is visibly leaving before it is gone.
    static let scrollFadeTop: CGFloat = rowHeight * 0.9

    /// And at the bottom, which is deeper.
    ///
    /// Figma `1059:4122` runs a gradient over the last 117 of the panel's 329,
    /// covering roughly the bottom of the list, so the last rows are visibly
    /// dissolving rather than cut off — the strongest signal that the list
    /// continues past the fold. 1.6 rows rather than the frame's ~2.2: their
    /// gradient fades to a colour and leaves the row faintly readable, this
    /// one fades to nothing, so the same depth would erase the last row
    /// instead of receding it.
    static let scrollFadeBottom: CGFloat = rowHeight * 1.6

    // MARK: Header block
    //
    // `1059:4122` replaces the old two-part chrome — an F1 mark and LIVE badge
    // above a circuit-name row — with one block: what is happening and when,
    // set large on the left, and the mark with the round number on the right.

    /// Vertical space the hardware cutout claims at the top of the panel.
    ///
    /// The left column starts at `horizontalPadding` (~30pt). A live title
    /// like `SPRINT QUALI · SQ1 LIVE` is ~138pt wide, so it ends around
    /// x=168 — inside the 185pt cutout (x=144…329 on a 472pt island). The
    /// left ear cannot hold that string, and shifting the column would
    /// break alignment with POS. The block drops below the cutout instead.
    ///
    /// Same formula the dormant race panel already uses: measured cutout
    /// plus `PanelLayout.topClearance`. A baked-in 40pt is 8pt of air on
    /// this 14-inch (32pt) and only 3pt on a 16-inch (~37pt).
    /// Cached: `visibleRows` reads this through `headerBlockHeight` on every
    /// layout pass. Walking `NSScreen.screens` and reading `safeAreaInsets`
    /// that often is real work for a value that only changes when displays
    /// do.
    private static var cachedClearance: CGFloat?

    static var notchClearance: CGFloat {
        if let cachedClearance { return cachedClearance }
        let screen = NSScreen.screens.first(where: \.hasPhysicalNotch)
        let cutout = screen?.notchSize.height ?? NotchMetrics.fallbackClosedSize.height
        let value = cutout + PanelLayout.topClearance
        cachedClearance = value
        return value
    }

    /// Drop the cache after a display reconfiguration, so the header clears
    /// whatever cutout the island has moved to.
    static func invalidateNotchClearance() { cachedClearance = nil }

    /// Laid-out height of the header's tallest column — the state line, the
    /// gap, and the countdown. JetBrains Mono sets at about 1.35x its point
    /// size.
    private static let headerContentHeight: CGFloat =
        stateSize * 1.35 + headerBlockGap + countdownSize * 1.35

    /// Height of the whole header block. Derived rather than the frame's flat
    /// 120, because the clearance has to come out of somewhere and the frame
    /// had ~14pt of slack in it anyway.
    static var headerBlockHeight: CGFloat {
        notchClearance + headerContentHeight + headerBlockPadding
    }

    /// Inset inside it. Figma leaves 24; at a fixed 256 island the header was
    /// eating 42% of the height and the list was down to two rows, so the
    /// slack comes out of here first.
    static let headerBlockPadding = s(10)

    /// Gap between the state line and the countdown under it.
    static let headerBlockGap = s(4)

    /// Gap between the mark and the round number.
    static let headerMarkGap = s(6)

    /// The mark, larger than the old band's.
    static let headerMarkHeight = s(27)

    /// The state line: `NEXT EVENT STARTING IN`, `SPRINT QUALI · LIVE`.
    static let stateSize = t(10)

    /// The countdown itself.
    static let countdownSize = t(24)

    /// `ROUND 14`.
    static let roundSize = t(10)

    /// Space between the last row and the footer. Figma leaves 29 here, which
    /// is where the bottom gradient does its work — trimmed for the same
    /// reason as `headerBlockPadding`, so the rows get the height instead.
    static let footerGap = s(12)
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

    /// Size of the notch content when expanded — ONE size, every state.
    ///
    /// Figma `1075:2870` (the loading frame) at 472×256. Loading, the timing
    /// terminal, the finished-session panel, the dormant race panel and the
    /// sign-in form all open to exactly this, so the island never resizes
    /// between states — it only ever morphs between closed and open.
    ///
    /// This used to be derived from `TerminalLayout`, and the terminal was
    /// therefore the thing that decided how big the island was. That is now
    /// inverted: this constant is the budget, and `TerminalLayout` derives
    /// its horizontal inset and row count to fit inside it (see
    /// `TerminalLayout.horizontalPadding` / `visibleRows`), so widening a
    /// column tightens the grid instead of growing the notch.
    static let openSize = CGSize(width: 472, height: 256)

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
