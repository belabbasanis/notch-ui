//
//  LiveQualifying.swift
//
//  The two live layouts: the collapsed pill and the expanded panel.
//
//  The collapsed pill has room for a phase badge, a clock and one datum. That
//  datum is the elimination bubble — the pair straddling the cut — rather than
//  the leader, because in Q1 and Q2 the leader is settled long before the
//  drama is. In Q3 nobody can be eliminated, so it falls back to pole.
//

import SwiftUI

// MARK: - Collapsed

struct LiveQualifyingPill: View {

    let state: SessionState
    /// Width of one ear. Nothing can be drawn over the physical notch, so the
    /// content lives in the strips either side of it.
    let earWidth: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(width: earWidth, alignment: .leading)
                .padding(.leading, 10)

            Spacer(minLength: notchWidth)

            trailing
                .frame(width: earWidth, alignment: .trailing)
                .padding(.trailing, 10)
        }
        .frame(height: height)
    }

    // MARK: Left ear — phase and clock

    private var leading: some View {
        HStack(spacing: 5) {
            // The flag dot doubles as the session's health indicator: it goes
            // red and the clock stops together, so a stopped clock never looks
            // like a frozen app.
            Circle()
                .fill(state.flag.color)
                .frame(width: 5, height: 5)

            Text(state.phaseLabel)
                .font(F1Theme.mono(10, .semibold))
                .foregroundStyle(F1Theme.ink)

            Text(state.clock.text)
                .font(F1Theme.mono(10, .medium))
                .foregroundStyle(state.clock.running ? F1Theme.inkMuted : F1Theme.f1)
                .contentTransition(.numericText(countsDown: true))
        }
    }

    // MARK: Right ear — the bubble

    @ViewBuilder
    private var trailing: some View {
        if let headline = state.headline {
            HStack(spacing: 5) {
                Text(headline.leading.code)
                    .font(F1Theme.mono(10, .semibold))
                    .foregroundStyle(F1Theme.ink)

                if let out = headline.trailing {
                    // The cut, drawn literally. Everything left of it survives.
                    Rectangle()
                        .fill(F1Theme.f1)
                        .frame(width: 1, height: 9)

                    Text(out.code)
                        .font(F1Theme.mono(10, .semibold))
                        .foregroundStyle(F1Theme.f1)
                } else {
                    Text(state.segment.leaderLabel)
                        .font(F1Theme.mono(8, .medium))
                        .tracking(0.6)
                        .foregroundStyle(F1Theme.inkMuted)
                }
            }
            .transition(.f1Row)
        } else {
            Text("—")
                .font(F1Theme.mono(10))
                .foregroundStyle(F1Theme.inkMuted)
        }
    }
}

// MARK: - Row selection

extension SessionState {

    /// The rows one binding of the terminal grid shows.
    ///
    /// `.standings` is the top of the order — who is quick. `.eliminations`
    /// starts at the cut position, so the first row is the last car through
    /// and everything under it is on the way out; that first row is the whole
    /// point, which is why it is the one drawn in white.
    ///
    /// Falls back to the standings whenever there is no cut, so Q3, practice
    /// and races cannot end up rendering an empty elimination table.
    func terminalRows(view: TerminalTableView) -> [TerminalRowModel] {
        let bests = bestSectors

        guard view == .eliminations, let cut else {
            return order.prefix(TerminalLayout.visibleRows).map { entry in
                TerminalRowModel(
                    entry: entry,
                    focused: entry.position == 1,
                    bestSectors: bests
                )
            }
        }

        return order
            .filter { $0.position >= cut }
            .prefix(TerminalLayout.visibleRows)
            .map { entry in
                TerminalRowModel(
                    entry: entry,
                    focused: entry.position == cut,
                    bestSectors: bests,
                    // The leader is never in this window; a POLE chip here
                    // would be an artefact of a driver having no gap yet.
                    showsLeaderChip: false
                )
            }
    }

    /// Header cell for the POS column. The elimination view recolours it and
    /// renames it — the single cell that separates the two Figma frames.
    func positionHeader(view: TerminalTableView) -> TerminalCell {
        view == .eliminations && cut != nil
            ? .chip("ELI", F1Theme.Terminal.deficit)
            : .chip("POS", F1Theme.Terminal.chip)
    }

    /// Right-hand header readout: how long is left in this segment.
    ///
    /// The Figma puts a countdown to the next event here. During a running
    /// session that is the wrong number by two orders of magnitude — nobody
    /// watching SQ1 wants hours to the race — so the slot keeps its shape and
    /// changes its subject. It turns red with the clock when a red flag stops
    /// the session, which is the only way a frozen readout is distinguishable
    /// from a frozen app.
    var terminalStatus: TerminalStatus {
        TerminalStatus(
            label: "\(phaseLabel) REMAINING:",
            value: clock.text,
            tint: clock.running ? F1Theme.Terminal.ok : F1Theme.Terminal.live
        )
    }
}

// MARK: - Expanded

/// The live timing screen, from Figma `1036:5124` / `1037:5310`.
///
/// This view holds no geometry and no styling of its own: it binds a
/// `SessionState` onto `TerminalPanel` and lets `TerminalLayout` own the
/// grid. Adding a column here means adding it to `TerminalColumn` and
/// `TerminalLayout.columns`, not to a stack in this file.
struct LiveQualifyingPanel: View {

    let state: SessionState

    /// Which binding is on stage. Owned by `NotchViewModel`, which also owns
    /// the animation that swaps it — see the motion rules in CLAUDE.md.
    let tableView: TerminalTableView

    /// Lights out, for the footer. Nil when the calendar has no time yet.
    let raceStart: Date?

    var animating: Bool

    var body: some View {
        TerminalPanel(
            title: state.circuitName,
            badge: state.segment.kindLabel,
            status: state.terminalStatus,
            ticking: animating,
            statusBadge: .live,
            positionHeader: state.positionHeader(view: tableView),
            rows: state.terminalRows(view: tableView),
            tableID: tableView.rawValue,
            footer: TerminalFooter.raceDetails(raceStart)
        )
    }
}

// MARK: - Previews
//
// All driven by SYNTHETIC data — see QualifyingPreviewData.swift. Real numbers
// only ever come from a replayed or live feed.

#Preview("Pill — every state") {
    VStack(spacing: 14) {
        ForEach(SessionState.previewAll, id: \.name) { item in
            VStack(spacing: 4) {
                Text(item.name)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)

                LiveQualifyingPill(
                    state: item.state,
                    earWidth: NotchMetrics.liveEarWidth,
                    notchWidth: 185,
                    height: 32
                )
                .frame(width: 185 + NotchMetrics.liveEarWidth * 2)
                .background(Color.black)
                .clipShape(NotchShape(topRadius: 6, bottomRadius: 14))
            }
        }
    }
    .padding(30)
    .background(Color.gray.opacity(0.35))
}

@MainActor
private func previewPanel(
    _ state: SessionState,
    view: TerminalTableView = .standings
) -> some View {
    LiveQualifyingPanel(
        state: state,
        tableView: view,
        raceStart: Date().addingTimeInterval(180_000),
        animating: true
    )
    .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
    .background(F1Theme.Terminal.screen)
}

#Preview("Panel — Q1 standings") { previewPanel(.previewQ1Closing) }

#Preview("Panel — Q1 drop zone") {
    previewPanel(.previewQ1Closing, view: .eliminations)
}

#Preview("Panel — red flag") { previewPanel(.previewRedFlag) }

#Preview("Panel — Q3") { previewPanel(.previewQ3) }

#Preview("Panel — practice") { previewPanel(.previewPractice) }
