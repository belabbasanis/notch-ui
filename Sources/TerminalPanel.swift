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
    case chip(String, Color)
    case blank

    /// Chips are ~3.25pt taller than plain text, which is why every row is
    /// pinned to `TerminalLayout.rowHeight` instead of hugging its content.
    var isChip: Bool { if case .chip = self { return true }; return false }
}

private struct TerminalCellView: View {

    let cell: TerminalCell
    let width: CGFloat

    var body: some View {
        switch cell {
        case .text(let value, let color):
            Text(value)
                .font(F1Theme.Terminal.mono(TerminalLayout.rowSize, .medium))
                .foregroundStyle(color)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)

        case .chip(let value, let fill):
            Text(value)
                .font(F1Theme.Terminal.mono(TerminalLayout.rowSize, .bold))
                .foregroundStyle(F1Theme.Terminal.screen)
                .lineLimit(1)
                .padding(.horizontal, TerminalLayout.chipPaddingH)
                .padding(.vertical, TerminalLayout.chipPaddingV)
                .frame(width: width, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: TerminalLayout.chipRadius, style: .continuous)
                        .fill(fill)
                )

        case .blank:
            Color.clear.frame(width: width, height: 1)
        }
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

/// The badge above the screen: LIVE while a session is running, FINISHED once
/// it is not.
enum TerminalStatusBadge: Equatable {
    case live
    case finished

    var label: String {
        switch self {
        case .live:     return "LIVE"
        case .finished: return "FINISHED"
        }
    }

    /// Muted for a finished session, so the eye is not pulled to a state
    /// nothing is happening in.
    var tint: Color {
        switch self {
        case .live:     return F1Theme.Terminal.live
        case .finished: return F1Theme.Terminal.muted
        }
    }
}

private struct StatusBadgeView: View {

    let badge: TerminalStatusBadge

    var body: some View {
        Text(badge.label)
            .font(F1Theme.Terminal.mono(TerminalLayout.statusBadgeSize, .bold))
            .foregroundStyle(badge.tint)
            .padding(.horizontal, TerminalLayout.statusBadgePaddingH)
            .padding(.vertical, TerminalLayout.statusBadgePaddingV)
            .background(
                RoundedRectangle(cornerRadius: TerminalLayout.statusBadgeRadius, style: .continuous)
                    .fill(badge.tint.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TerminalLayout.statusBadgeRadius, style: .continuous)
                    .strokeBorder(badge.tint, lineWidth: TerminalLayout.statusBadgeBorder)
            )
    }
}

/// The F1 mark.
///
/// Loaded from the bundled PNG by URL rather than by `Image("f1-logo")`: the
/// target copies `Resources/` verbatim into the bundle and has no asset
/// catalog, so the name lookup would fail silently and leave a blank band.
private struct F1Mark: View {

    private static let image: NSImage? = Bundle.main
        .url(forResource: "f1-logo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: TerminalLayout.markWidth, height: TerminalLayout.bandHeight)
        } else {
            Text("F1")
                .font(F1Theme.Terminal.mono(TerminalLayout.titleSize, .bold))
                .foregroundStyle(F1Theme.f1)
                .frame(
                    width: TerminalLayout.markWidth,
                    height: TerminalLayout.bandHeight,
                    alignment: .leading
                )
        }
    }
}

// MARK: - Header status

/// The right-hand readout in the screen header: a muted label and a coloured
/// value. Live sessions put the segment clock here; everything else puts the
/// countdown to whatever is on track next.
struct TerminalStatus: Equatable {
    let label: String
    let value: String
    let tint: Color

    /// `NEXT EVENT: 6H 51M`, as designed. Coarse on purpose — the value is
    /// only re-read once a minute, so seconds would be a lie most of the time.
    static func nextEvent(_ label: String, until date: Date, now: Date = .now) -> TerminalStatus {
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0 else {
            return TerminalStatus(label: label, value: "NOW", tint: F1Theme.Terminal.ok)
        }

        let days = Int(remaining) / 86_400
        let hours = (Int(remaining) % 86_400) / 3_600
        let minutes = (Int(remaining) % 3_600) / 60

        let value: String
        if days > 0        { value = "\(days)D \(hours)H" }
        else if hours > 0  { value = "\(hours)H \(minutes)M" }
        else               { value = "\(minutes)M" }

        return TerminalStatus(label: label, value: value, tint: F1Theme.Terminal.ok)
    }
}

// MARK: - Panel

/// The whole expanded screen. Both the live panel and the finished-session
/// panel are this view with different bindings.
struct TerminalPanel: View {

    /// Circuit name, in the design's one non-JetBrains face.
    let title: String

    /// Session badge beside it — `SPRINT QUALI`, `PRACTICE`.
    let badge: String

    /// Right-hand readout. Ticks itself when it is a countdown, so it is
    /// passed as a closure of "now" rather than a fixed value.
    let status: TerminalStatus

    /// Whether the status value should re-render every minute.
    var ticking: Bool = false

    let statusBadge: TerminalStatusBadge

    /// The POS header cell. Swapped for a warm `ELI` chip in the elimination
    /// view — that single cell is the whole difference between the two Figma
    /// frames' headers.
    let positionHeader: TerminalCell

    let rows: [TerminalRowModel]

    /// Identity for the row set. Changing it makes SwiftUI transition the
    /// table rather than interpolate one set of strings into another, which
    /// is what lets the standings/elimination swap materialize.
    let tableID: Int

    let footer: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            band
                .padding(.top, TerminalLayout.bandTopPadding)
                .padding(.bottom, TerminalLayout.bandBottomPadding)

            screen
        }
        .padding(.horizontal, TerminalLayout.horizontalPadding)
        .padding(.bottom, TerminalLayout.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Band
    //
    // Sits BESIDE the hardware cutout, not below it. The island is 608pt wide
    // and the notch is ~185, so the mark at the left inset and the badge at
    // the right inset are both a long way clear of it. Stacking this band
    // under the notch instead would push the whole screen down by the height
    // of the cutout for no gain.

    private var band: some View {
        HStack(spacing: 0) {
            F1Mark
                .init()
            Spacer(minLength: 0)
            StatusBadgeView(badge: statusBadge)
        }
        .frame(height: TerminalLayout.bandHeight)
    }

    // MARK: Screen

    private var screen: some View {
        VStack(alignment: .leading, spacing: TerminalLayout.sectionGap) {
            header
            DottedRule()
            grid
            DottedRule()
            footerRow
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: TerminalLayout.titleGap) {
                Text(title.uppercased())
                    .font(F1Theme.Terminal.title(TerminalLayout.titleSize))
                    .foregroundStyle(F1Theme.Terminal.text)
                    .lineLimit(1)

                Text(badge)
                    .font(F1Theme.Terminal.mono(TerminalLayout.badgeSize, .bold))
                    .foregroundStyle(F1Theme.Terminal.text)
                    .padding(.horizontal, TerminalLayout.chipPaddingH)
                    .padding(.vertical, TerminalLayout.chipPaddingV)
                    .background(
                        RoundedRectangle(cornerRadius: TerminalLayout.chipRadius, style: .continuous)
                            .fill(F1Theme.Terminal.pill)
                    )
            }

            Spacer(minLength: 8)

            statusReadout
        }
        .frame(height: TerminalLayout.headerHeight)
    }

    @ViewBuilder
    private var statusReadout: some View {
        HStack(spacing: TerminalLayout.statusGap) {
            Text(status.label)
                .font(F1Theme.Terminal.mono(TerminalLayout.statusSize, .medium))
                .foregroundStyle(F1Theme.Terminal.muted)

            Text(status.value)
                .font(F1Theme.Terminal.mono(TerminalLayout.statusSize, .bold))
                .foregroundStyle(status.tint)
                .contentTransition(.numericText(countsDown: true))
        }
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: Grid

    private var grid: some View {
        VStack(alignment: .leading, spacing: TerminalLayout.gridInnerGap) {
            headerRow
            DottedRule()
            standings
        }
    }

    private var headerRow: some View {
        TerminalGridRow(
            cells: TerminalColumn.allCases.map { column in
                column == .position
                    ? positionHeader
                    : .chip(column.headerLabel, F1Theme.Terminal.chip)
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
            ForEach(paddedRows) { row in
                TerminalGridRow(cells: row.cells)
                    .frame(height: TerminalLayout.rowHeight, alignment: .center)
            }
        }
        .padding(.top, TerminalLayout.listTopPadding)
        .id(tableID)
        .transition(rowTransition)
    }

    private var paddedRows: [TerminalRowModel] {
        let visible = Array(rows.prefix(TerminalLayout.visibleRows))
        guard visible.count < TerminalLayout.visibleRows else { return visible }

        // Negative ids so a filler can never collide with a driver number.
        let filler = (visible.count..<TerminalLayout.visibleRows).map { index in
            TerminalRowModel(id: -(index + 1), cells: Array(repeating: .blank, count: 7))
        }
        return visible + filler
    }

    /// Content materializes, per the project's motion rules — blur, scale and
    /// opacity together, top-anchored, no horizontal offset. Reduced motion
    /// gets the plain opacity equivalent.
    private var rowTransition: AnyTransition {
        reduceMotion ? .opacity : .materialize(anchor: .top, blur: 6, scale: 0.98)
    }

    private var footerRow: some View {
        Text(footer)
            .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .regular))
            .foregroundStyle(F1Theme.Terminal.muted)
            .lineLimit(1)
            .frame(height: TerminalLayout.footerHeight, alignment: .leading)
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
            gapCell = .chip(entry.leaderLabel, F1Theme.Terminal.chip)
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
            return .chip(value, F1Theme.Terminal.best)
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
        title: "Zandvoort",
        badge: "SPRINT QUALI",
        status: TerminalStatus(
            label: "SQ1 REMAINING:", value: "4:32", tint: F1Theme.Terminal.ok
        ),
        statusBadge: .live,
        positionHeader: .chip("POS", F1Theme.Terminal.chip),
        rows: SessionState.previewQ1.terminalRows(view: .standings),
        tableID: 0,
        footer: TerminalFooter.raceDetails(Date().addingTimeInterval(180_000))
    )
    .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
    .background(F1Theme.Terminal.screen)
}

#Preview("Eliminations") {
    TerminalPanel(
        title: "Zandvoort",
        badge: "SPRINT QUALI",
        status: TerminalStatus(
            label: "SQ1 REMAINING:", value: "0:48", tint: F1Theme.Terminal.ok
        ),
        statusBadge: .live,
        positionHeader: .chip("ELI", F1Theme.Terminal.deficit),
        rows: SessionState.previewQ1.terminalRows(view: .eliminations),
        tableID: 1,
        footer: TerminalFooter.raceDetails(Date().addingTimeInterval(180_000))
    )
    .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
    .background(F1Theme.Terminal.screen)
}
