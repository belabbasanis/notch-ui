//
//  TerminalPanel.swift
//
//  The expanded island as a piece of timing-screen hardware.
//
//  From the Figma frames `1036:5124` (standings) and `1037:5310`
//  (eliminations) in Bermuda-DPT. The two frames are one layout with two
//  bindings — the elimination view swaps the POS header chip for a warm ELI
//  chip and re-windows the rows onto the drop zone — so they are one view
//  here, not two.
//
//  Everything visual is assembled from four primitives:
//
//    TerminalChipCell   an inverted cell: light fill, screen-coloured ink
//    TerminalTextCell   a plain cell: coloured ink, no fill
//    DottedRule         the hairline that divides the screen into bands
//    TerminalPanel      the shell that stacks them
//
//  Column geometry is NOT expressed in the views. Every cell takes its width
//  from `TerminalLayout.columns` by ordinal, so the header row and the data
//  rows are laid out by the same array and physically cannot drift apart.
//

import AppKit
import SwiftUI

// MARK: - Columns

/// The seven columns, in order. The raw value indexes
/// `TerminalLayout.columns`, which is the single source of width.
enum TerminalColumn: Int, CaseIterable {
    case position, driver, team, gap, sector1, sector2, sector3

    var width: CGFloat { TerminalLayout.columns[rawValue] }

    /// Header label. `position` is the only one that varies — it becomes
    /// `ELI` in the elimination view.
    var headerLabel: String {
        switch self {
        case .position: return "POS"
        case .driver:   return "DRIVER"
        case .team:     return "TEAM"
        case .gap:      return "GAP"
        case .sector1:  return "SEC 1"
        case .sector2:  return "SEC 2"
        case .sector3:  return "SEC 3"
        }
    }
}

// MARK: - Cells

/// How one cell paints.
///
/// A cell is either plain ink on the screen, or an inverted chip: a light
/// fill with the screen colour punched out of it. The chip is the design's
/// only emphasis mechanism — it is how POLE, the column headers and a
/// session-best sector all announce themselves — so it is modelled once here
/// rather than re-styled at each call site.
enum TerminalCell: Equatable {
    case text(String, Color)
    /// A column header: no fill, recessed type, but still carrying the chip's
    /// horizontal padding so it sits where a chip's label would.
    case header(String)
    case chip(String, TerminalChipStyle)
    case blank

    /// Chips are taller than plain text, which is why every row is pinned to
    /// `TerminalLayout.rowHeight` instead of hugging its content.
    var isChip: Bool { if case .chip = self { return true }; return false }
}

/// The chips that carry a result.
///
/// Column headers are deliberately absent: `1043:3738` strips their fill and
/// leaves plain 60% white type, so the only filled cells on the screen are the
/// two that mean something — the leader, and a session best.
enum TerminalChipStyle: Equatable {
    /// POLE on the leader's gap. Solid white, screen-coloured ink.
    case leader
    /// A session-best sector.
    case best
    /// The `ELI` header in the elimination view.
    case eliminated

    var fill: Color {
        switch self {
        case .leader:     return F1Theme.Terminal.leaderChip
        case .best:       return F1Theme.Terminal.bestChip
        case .eliminated: return F1Theme.Terminal.eliminatedChip
        }
    }

    /// The leader chip is the only inverted one left; the coloured fills are
    /// dark enough to carry white type (white on `#570fff` is 7.2:1).
    var ink: Color {
        self == .leader ? F1Theme.Terminal.screen : F1Theme.Terminal.text
    }
}

private struct TerminalCellView: View {

    let cell: TerminalCell
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch cell {
        case .text(let value, let color):
            label(value, weight: .medium, color: color, chip: nil, padded: false)
        case .header(let value):
            label(value, weight: .bold, color: F1Theme.Terminal.headerLabel,
                  chip: nil, padded: true)
        case .chip(let value, let style):
            label(value, weight: .bold, color: style.ink, chip: style, padded: true)
        case .blank:
            Color.clear.frame(width: width, height: 1)
        }
    }

    /// One cell.
    ///
    /// Both branches build a structurally identical `Text`, so SwiftUI keeps
    /// its identity when a plain cell becomes a chip: the number stays put and
    /// only the fill arrives. Building two separate `Text` views — which is
    /// what a `switch` in `body` does — made the digits crossfade into
    /// themselves on every session-best.
    private func label(
        _ value: String,
        weight: Font.Weight,
        color: Color,
        chip: TerminalChipStyle?,
        padded: Bool
    ) -> some View {
        Text(value)
            .font(F1Theme.Terminal.mono(TerminalLayout.rowSize, weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, padded ? TerminalLayout.chipPaddingH : 0)
            .padding(.vertical, padded ? TerminalLayout.chipPaddingV : 0)
            .frame(width: width, alignment: .leading)
            .background(chipBackground(chip))
    }

    /// The fill. Grows from the cell's own leading edge — origin-aware, per
    /// the popover rule — and never from nothing: 0.93, not 0.
    @ViewBuilder
    private func chipBackground(_ style: TerminalChipStyle?) -> some View {
        if let style {
            let shape = RoundedRectangle(
                cornerRadius: TerminalLayout.chipRadius, style: .continuous
            )
            shape
                .fill(style.fill)
                .overlay(shape.fill(F1Theme.Terminal.chipInnerShadow))
                .transition(chipTransition)
                // Scoped to this shape so it colours the arrival without
                // becoming a second driver for `phase` (CLAUDE.md motion §3).
                .transaction { transaction in
                    transaction.animation = reduceMotion
                        ? .easeInOut(duration: 0.2)
                        : F1Theme.Terminal.chipArrival
                }
        }
    }

    private var chipTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .scale(scale: 0.93, anchor: .leading).combined(with: .opacity)
    }
}

// MARK: - Rows

/// One line of the grid: seven cells, in `TerminalColumn` order.
struct TerminalRowModel: Identifiable, Equatable {
    let id: Int
    let cells: [TerminalCell]
}

private struct TerminalGridRow: View {

    let cells: [TerminalCell]

    var body: some View {
        HStack(spacing: TerminalLayout.columnGap) {
            ForEach(TerminalColumn.allCases, id: \.rawValue) { column in
                TerminalCellView(
                    cell: cells.indices.contains(column.rawValue) ? cells[column.rawValue] : .blank,
                    width: column.width
                )
            }
        }
    }
}

// MARK: - Rule

/// The hairline between bands.
///
/// Drawn as a dashed stroke rather than shipped as the Figma's 962x2 PNG: the
/// asset is a raster of a 2-on / 3-off pattern, and a stroke reproduces it at
/// any width and any backing scale without resampling. The colour is sampled
/// from the asset itself — a cool near-black that is much darker than the
/// muted text it sits between.
private struct DottedRule: View {
    var body: some View {
        Rectangle()
            .fill(F1Theme.Terminal.rule)
            .frame(height: TerminalLayout.ruleHeight)
            .mask {
                GeometryReader { proxy in
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: proxy.size.height / 2))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 2))
                    }
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: proxy.size.height,
                            dash: TerminalLayout.ruleDash
                        )
                    )
                    .foregroundStyle(.black)
                }
            }
    }
}

// MARK: - Status band

/// The F1 mark.
///
/// Loaded from the bundled PNG by URL rather than by `Image("f1-logo")`: the
/// target copies `Resources/` verbatim into the bundle and has no asset
/// catalog, so the name lookup would fail silently and leave a blank band.
struct F1Mark: View {

    /// Height of the mark. Width follows the asset's 16:9 box.
    var height: CGFloat = TerminalLayout.headerMarkHeight

    private var width: CGFloat { height * (42.667 / 24) }

    private static let image: NSImage? = Bundle.main
        .url(forResource: "f1-logo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: width, height: height)
        } else {
            Text("F1")
                .font(F1Theme.Terminal.mono(height * 0.62, .bold))
                .foregroundStyle(F1Theme.f1)
                .frame(width: width, height: height, alignment: .leading)
        }
    }
}

// MARK: - Header status

/// The right-hand readout in the screen header: a muted label and a coloured
/// value. Live sessions put the segment clock here; everything else puts the
/// countdown to whatever is on track next.
struct TerminalStatus: Equatable {

    /// The small line above the countdown. Carries the event state:
    /// `NEXT EVENT STARTING IN` when nothing is running, `SPRINT QUALI · LIVE`
    /// while it is, `QUALIFYING · FINISHED` once it is not.
    let state: String

    /// The large readout under it.
    let value: String

    let tint: Color

    /// Set for the final ten seconds of a running segment, when each tick
    /// gets a pulse.
    var pulses: Bool = false

    /// When set, the header recomputes `value` from this instant every
    /// second. Needed because the string includes seconds (`6H 51M 23S`)
    /// and the session feed will not re-emit a result whose classification
    /// has not changed.
    var until: Date? = nil

    /// `6H 51M 23S`. Coarse above a day, to the second below it — the last
    /// minute of a session is worth counting properly.
    static func countdown(_ state: String, until date: Date, now: Date = .now) -> TerminalStatus {
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0 else {
            return TerminalStatus(state: state, value: "NOW", tint: F1Theme.Terminal.ok, until: date)
        }

        let total = Int(remaining)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        let value: String
        if total >= 86_400 { value = "\(total / 86_400)D \((total % 86_400) / 3600)H" }
        else if hours > 0  { value = "\(hours)H \(minutes)M \(seconds)S" }
        else if minutes > 0 { value = "\(minutes)M \(seconds)S" }
        else                { value = "\(seconds)S" }

        return TerminalStatus(state: state, value: value, tint: F1Theme.Terminal.ok, until: date)
    }
}

// MARK: - Panel

/// The whole expanded screen. Both the live panel and the finished-session
/// panel are this view with different bindings.
struct TerminalPanel: View {

    /// Header readout. A status with `until` set ticks itself at 1 Hz;
    /// everything else is a snapshot from the session feed.
    let status: TerminalStatus

    /// When false, even a countdown `until` is frozen (previews, collapsed).
    var ticking: Bool = false

    /// The POS header cell. Swapped for a warm `ELI` chip in the elimination
    /// view — that single cell is the whole difference between the two Figma
    /// frames' headers.
    let positionHeader: TerminalCell

    let rows: [TerminalRowModel]

    /// When set, the grid is replaced by the lap chart. The two occupy exactly
    /// the same height (`TerminalLayout.gridBlockHeight`), so swapping between
    /// them never resizes the island.
    var traces: [LapTrace]? = nil

    /// Championship round, shown under the mark.
    var round: Int? = nil

    /// Raised while the pointer is over the scrolling list, so the owner can
    /// suspend auto-rotation and the collapse gesture.
    var onListHover: ((Bool) -> Void)? = nil

    /// Identity for the row set. Changing it makes SwiftUI transition the
    /// table rather than interpolate one set of strings into another, which
    /// is what lets the standings/elimination swap materialize.
    let tableID: Int

    let footer: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Drives the entrance stagger. Flipped once on appear so each row can
    /// carry its own delay.
    @State private var revealed = false

    var body: some View {
        VStack(spacing: 0) {
            headerBlock
            screen
                .padding(.horizontal, TerminalLayout.horizontalPadding)
        }
        .padding(.bottom, TerminalLayout.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(halo)
        .overlay(alignment: .top) { topScrim }
    }

    // MARK: Header
    //
    // One block, from Figma `1059:4122`: the event state and its countdown set
    // large on the left, the mark and the round number on the right. The mark
    // sits in the right ear, clear of the cutout. The state line does not —
    // a live title is wider than the left ear — so `notchClearance` drops
    // the whole block below the hardware.
    //
    // It replaces two separate pieces of chrome: a band carrying the F1 mark
    // and a LIVE badge, and a row carrying the circuit name and a small
    // readout. The state line absorbed the badge, and the countdown absorbed
    // the readout.

    private var headerBlock: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: TerminalLayout.headerBlockGap) {
                Text(status.state)
                    .font(F1Theme.Terminal.mono(TerminalLayout.stateSize, .bold))
                    .foregroundStyle(F1Theme.Terminal.muted)

                countdownReadout
            }

            Spacer(minLength: TerminalLayout.columnGap)

            VStack(alignment: .trailing, spacing: TerminalLayout.headerMarkGap) {
                F1Mark(height: TerminalLayout.headerMarkHeight)

                if let round {
                    Text("ROUND \(round)")
                        .font(F1Theme.Terminal.title(TerminalLayout.roundSize))
                        .foregroundStyle(F1Theme.Terminal.text.opacity(0.7))
                }
            }
        }
        .lineLimit(1)
        // Horizontally the block lines up with the table, not with its own
        // 24pt inset — in the Figma frame the state line and the POS column
        // start on the same x. Only the vertical inset is the block's own.
        .padding(.horizontal, TerminalLayout.horizontalPadding)
        // Asymmetric: the top inset clears the hardware cutout, which the
        // frame did not have to think about. See `notchClearance`.
        .padding(.top, TerminalLayout.notchClearance)
        .padding(.bottom, TerminalLayout.headerBlockPadding)
        .frame(height: TerminalLayout.headerBlockHeight, alignment: .top)
    }

    /// Only the digits sit in the `TimelineView`. Wrapping the whole panel
    /// (the old result path) rebuilt the grid every tick and still only
    /// fired once a minute, so the seconds sat frozen until the table
    /// rotated and remounted the view.
    @ViewBuilder
    private var countdownReadout: some View {
        if ticking, let until = status.until {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                countdownText(
                    TerminalStatus.countdown(status.state, until: until, now: context.date)
                )
            }
        } else {
            countdownText(status)
        }
    }

    private func countdownText(_ status: TerminalStatus) -> some View {
        Text(status.value)
            .font(F1Theme.Terminal.mono(TerminalLayout.countdownSize, .bold))
            .foregroundStyle(status.tint)
            .contentTransition(.numericText(countsDown: true))
            // One bump per tick through the final ten seconds. 180ms
            // total, so it has always finished before the next second
            // lands and two pulses can never overlap.
            .keyframeAnimator(
                initialValue: 1.0,
                trigger: status.value
            ) { view, scale in
                view.scaleEffect(
                    status.pulses && !reduceMotion ? scale : 1,
                    anchor: .leading
                )
            } keyframes: { _ in
                CubicKeyframe(1.06, duration: 0.06)
                CubicKeyframe(1.0, duration: 0.12)
            }
    }

    // MARK: Depth    // MARK: Depth
    //
    // Two atmospheric layers from Figma `1040:21594`. Both are clipped by the
    // island's own `NotchShape` — the caller applies it — so neither spills
    // onto the desktop the notch floats over. In the Figma frame the halo sits
    // on the board's dark page background; here it can only ever light the
    // panel's own lower half.

    /// Darkens the strip around the hardware cutout so the logo and the LIVE
    /// badge sit on something, rather than floating on bare glass.
    private var topScrim: some View {
        LinearGradient(
            colors: [.black.opacity(TerminalLayout.scrimOpacity), .clear],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: TerminalLayout.scrimHeight)
        .allowsHitTesting(false)
    }

    /// The soft lift under the lower half of the screen.
    ///
    /// Figma draws this as a 428.5-radius circle under a 200 Gaussian blur.
    /// A blurred circle IS a radial gradient once the blur is this large
    /// relative to the radius, so it is rebuilt as one — a live 200pt blur
    /// would cost a full-surface offscreen pass on every frame of the
    /// open/close morph to reproduce something a gradient gives for free.
    private var halo: some View {
        GeometryReader { proxy in
            RadialGradient(
                stops: TerminalLayout.haloStops.map { stop in
                    Gradient.Stop(
                        color: F1Theme.Terminal.halo.opacity(stop.opacity),
                        location: stop.location
                    )
                },
                center: UnitPoint(
                    x: 0.5,
                    y: proxy.size.height > 0
                        ? TerminalLayout.haloCenterY / proxy.size.height
                        : 1
                ),
                startRadius: 0,
                endRadius: TerminalLayout.haloRadius
            )
        }
        .allowsHitTesting(false)
    }

    // MARK: Screen

    /// No dotted rules. `1059:4122` removes all three; the bands are held
    /// apart by spacing alone, which is quieter and leaves the panel's only
    /// horizontal lines to the chart's own gridlines.
    private var screen: some View {
        VStack(alignment: .leading, spacing: 0) {
            grid
            Spacer(minLength: TerminalLayout.footerGap)
            footerRow
        }
    }

    // MARK: Grid

    @ViewBuilder
    private var grid: some View {
        if let traces {
            // Same skeleton as the table — heading, rule, body — so the two
            // put their rules on identical lines. The sector bar takes the
            // column headers' slot; it is the chart's heading.
            VStack(alignment: .leading, spacing: TerminalLayout.gridInnerGap) {
                SectorBar(traces: traces)
                    .frame(height: TerminalLayout.chipHeight)
                    .padding(.vertical, TerminalLayout.headerRowPadding)
                LapChart(traces: traces)
                    .padding(.top, TerminalLayout.listTopPadding)
            }
            .id(tableID)
            .transition(rowTransition)
        } else {
            VStack(alignment: .leading, spacing: TerminalLayout.gridInnerGap) {
                headerRow
                standings
            }
        }
    }

    private var headerRow: some View {
        TerminalGridRow(
            cells: TerminalColumn.allCases.map { column in
                column == .position
                    ? positionHeader
                    : .header(column.headerLabel)
            }
        )
        .padding(.vertical, TerminalLayout.headerRowPadding)
    }

    /// The rows themselves.
    ///
    /// Height is pinned per row and the list is padded to
    /// `TerminalLayout.visibleRows` with blanks, so a segment with fewer cars
    /// than the table can hold — Q3, or the first minute of a session before
    /// the order arrives — does not collapse the panel and re-expand it as
    /// cars appear.
    private var standings: some View {
        VStack(alignment: .leading, spacing: TerminalLayout.rowGap) {
            ForEach(Array(scrollRows.enumerated()), id: \.element.id) { index, row in
                TerminalGridRow(cells: row.cells)
                    .frame(height: TerminalLayout.rowHeight, alignment: .center)
                    // Rows moving between positions get their own, calmer
                    // spring — the ambient phase transaction is tuned for the
                    // collapsed pill widening, and its 0.22 bounce reads as
                    // toy-like on a timing sheet. Scoped with `.transaction`
                    // rather than `.animation(value:)` so it recolours the
                    // curve without becoming a second driver for `phase`.
                    .transaction { transaction in
                        guard transaction.animation != nil else { return }
                        transaction.animation = reduceMotion
                            ? NotchViewModel.reducedMotionAnimation
                            : NotchViewModel.reorderAnimation
                    }
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed || reduceMotion ? 0 : 6)
                    .animation(entrance(row: index), value: revealed)
            }
        }
        .padding(.top, TerminalLayout.listTopPadding)
        // Clamped at render, not just at input. The row count changes under
        // the scroll — 22 in the standings, 7 in the drop zone — so an offset
        // that was valid a moment ago can point past the end of a shorter
        // list, which showed as an empty table.
        .offset(y: -min(scrollOffset, maxScroll))
        .frame(height: TerminalLayout.listHeight, alignment: .top)
        .clipped()
        // The fade is a MASK on the viewport, not an animation on the rows: a
        // row's opacity is purely a function of where it currently sits, so it
        // dissolves as it reaches an edge and only returns by being scrolled
        // back into view.
        .mask(scrollFadeMask)
        .id(tableID)
        .transition(rowTransition)
        .onAppear { revealed = true }
        .onDisappear { revealed = false; endScrollCapture() }
        .onHover(perform: handleListHover)
        // Each binding is its own list. Rotating to the drop zone or the chart
        // and back starts at the top rather than wherever the previous one was
        // left.
        .onChange(of: tableID) { _, _ in scrollOffset = 0 }
        .onChange(of: maxScroll) { _, limit in
            scrollOffset = min(scrollOffset, limit)
        }
    }

    // MARK: Scrolling
    //
    // Hand-rolled rather than a `ScrollView`, for two reasons. A `ScrollView`
    // renders nothing under `ImageRenderer`, so the list could not be checked
    // without launching the app; and its pan gesture fights the island's own
    // collapse-drag, which is registered `including: .subviews` and therefore
    // wins. An offset plus a scroll-wheel monitor has neither problem and
    // matches how the island already does momentum (`NotchContentView`).

    /// How far the list is scrolled, in points. Zero is the top.
    @State private var scrollOffset: CGFloat = 0

    /// Local scroll-wheel monitor, live only while the pointer is over the
    /// list. A monitor avoids putting an `NSView` in the hit-test path, which
    /// would swallow the taps that rotate the panel.
    @State private var scrollMonitor: Any?

    /// Total height of the rows, so scrolling can stop at the last one.
    private var contentHeight: CGFloat {
        let count = CGFloat(scrollRows.count)
        return TerminalLayout.listTopPadding
            + TerminalLayout.rowHeight * count
            + TerminalLayout.rowGap * max(count - 1, 0)
    }

    private var maxScroll: CGFloat {
        max(0, contentHeight - TerminalLayout.listHeight)
    }

    private func handleListHover(_ hovering: Bool) {
        onListHover?(hovering)
        hovering ? beginScrollCapture() : endScrollCapture()
    }

    private func beginScrollCapture() {
        // Tear down any previous monitor first. Relying on the nil check alone
        // leaked one per rebuild, and every live monitor swallows the scroll
        // event, so the leak read as scrolling going dead.
        endScrollCapture()
        guard maxScroll > 0 else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // `scrollingDeltaY` already carries the trackpad's own momentum,
            // so inertia comes free and feels like the rest of the system.
            scrollOffset = min(max(scrollOffset - event.scrollingDeltaY, 0), maxScroll)
            return nil
        }
    }

    private func endScrollCapture() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
    }

    /// Opaque through the middle, transparent at both edges.
    ///
    /// The top fade sits directly under the header rule, so a row dissolves as
    /// it approaches the column headers rather than sliding under them.
    private var scrollFadeMask: some View {
        let top = TerminalLayout.scrollFadeTop / TerminalLayout.listHeight
        let bottom = TerminalLayout.scrollFadeBottom / TerminalLayout.listHeight
        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: top),
                .init(color: .black, location: 1 - bottom),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Entrance timing for one row.
    ///
    /// The stagger is applied OUTSIDE the reorder `.transaction`, so the two
    /// never contend: the transaction recolours movement inside a row, the
    /// stagger owns the row's arrival.
    private func entrance(row index: Int) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.2) }
        // Only the first screenful staggers. Twenty-two rows at 30ms would be
        // a 660ms tail on a surface that opens on hover, and everything past
        // the fifth row is below the fold anyway.
        let staggered = min(index, TerminalLayout.visibleRows - 1)
        return F1Theme.swap.delay(Double(staggered) * F1Theme.Terminal.gridStagger)
    }

    /// Every row, not just the visible five — the list scrolls.
    ///
    /// Still padded when the field is shorter than the window, so a segment
    /// with three cars left does not collapse the panel and re-expand it as
    /// the others appear.
    private var scrollRows: [TerminalRowModel] {
        guard rows.count < TerminalLayout.visibleRows else { return rows }

        // Negative ids so a filler can never collide with a driver number.
        let filler = (rows.count..<TerminalLayout.visibleRows).map { index in
            TerminalRowModel(id: -(index + 1), cells: Array(repeating: .blank, count: 7))
        }
        return rows + filler
    }

    /// Content materializes, per the project's motion rules — blur, scale and
    /// opacity together, top-anchored, no horizontal offset. Reduced motion
    /// gets the plain opacity equivalent.
    private var rowTransition: AnyTransition {
        reduceMotion ? .opacity : .materialize(anchor: .top, blur: 6, scale: 0.98)
    }

    /// The chart names itself and its two laps down here; the table uses the
    /// line for race details. Same height either way.
    @ViewBuilder
    private var footerRow: some View {
        if let traces {
            LapChartLegend(traces: traces)
        } else {
            Text(footer)
                .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .regular))
                .foregroundStyle(F1Theme.Terminal.muted)
                .lineLimit(1)
                .frame(height: TerminalLayout.footerHeight, alignment: .leading)
        }
    }
}

// MARK: - Row construction

extension TerminalRowModel {

    /// Build one row from a timing entry.
    ///
    /// - Parameters:
    ///   - focused: draws the position number in white. That is the leader in
    ///     the standings view and the last surviving car in the elimination
    ///     view — in both cases the row the view exists to point at.
    ///   - bestSectors: the session's fastest sector times, for the purple
    ///     chips. Passed in rather than recomputed per row.
    ///   - showsLeaderChip: whether a zero gap should render as an inverted
    ///     POLE chip. False in the elimination view, which never contains the
    ///     leader and should not invent one.
    init(
        entry: SessionEntry,
        focused: Bool,
        bestSectors: [TimeInterval?],
        showsLeaderChip: Bool = true
    ) {
        let gapCell: TerminalCell
        if let override = entry.gapOverride {
            gapCell = .text(override, F1Theme.Terminal.deficit)
        } else if entry.gap == 0, showsLeaderChip {
            gapCell = .chip(entry.leaderLabel, .leader)
        } else if entry.gap == nil {
            gapCell = .text("—", F1Theme.Terminal.muted)
        } else {
            gapCell = .text(entry.gapText, F1Theme.Terminal.deficit)
        }

        let sectorCells: [TerminalCell] = (0..<3).map { index in
            let value = entry.sectorText(index)
            guard
                let own = entry.sectors.indices.contains(index) ? entry.sectors[index] : nil,
                let best = bestSectors.indices.contains(index) ? bestSectors[index] : nil,
                // Times are quoted to a millisecond, so compare at that
                // resolution rather than exactly — two drivers who both set
                // 21.082 should both be purple, and floating-point equality
                // on a decoded JSON double is not something to bet a chip on.
                abs(own - best) < 0.0005
            else {
                return .text(value, F1Theme.Terminal.muted)
            }
            return .chip(value, .best)
        }

        self.init(
            id: entry.driverNumber,
            cells: [
                .text(
                    String(format: "%02d", entry.position),
                    focused ? F1Theme.Terminal.text : F1Theme.Terminal.muted
                ),
                .text(entry.last.uppercased(), F1Theme.Terminal.text),
                .text(entry.team, F1Theme.Terminal.muted),
                gapCell,
            ] + sectorCells
        )
    }
}

// MARK: - Footer copy

enum TerminalFooter {

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE h:mm a"
        return formatter
    }()

    /// `RACE DETAILS: SUNDAY 9:00 AM`, in the viewer's own time zone — a race
    /// start quoted in UTC is not a time anyone can plan around.
    static func raceDetails(_ start: Date?) -> String {
        guard let start else { return "RACE DETAILS: TBC" }
        return "RACE DETAILS: \(formatter.string(from: start).uppercased())"
    }
}

// MARK: - Previews

#Preview("Standings") {
    TerminalPanel(
        status: TerminalStatus(
            state: "SPRINT QUALI · SQ1 LIVE", value: "4M 32S", tint: F1Theme.Terminal.ok
        ),
        positionHeader: .header("POS"),
        rows: SessionState.previewQ1.terminalRows(view: .standings),
        tableID: 0,
        footer: TerminalFooter.raceDetails(Date().addingTimeInterval(180_000))
    )
    .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
    .background(F1Theme.Terminal.screen)
}

#Preview("Eliminations") {
    TerminalPanel(
        status: TerminalStatus(
            state: "SPRINT QUALI · SQ1 LIVE", value: "48S", tint: F1Theme.Terminal.ok
        ),
        positionHeader: .chip("ELI", .eliminated),
        rows: SessionState.previewQ1.terminalRows(view: .eliminations),
        tableID: 1,
        footer: TerminalFooter.raceDetails(Date().addingTimeInterval(180_000))
    )
    .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
    .background(F1Theme.Terminal.screen)
}
