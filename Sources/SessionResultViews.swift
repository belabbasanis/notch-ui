//
//  SessionResultViews.swift
//
//  The "what just happened" layouts: a collapsed pill and an expanded panel
//  for a finished session.
//
//  Deliberately the same skeleton as the live pair rather than a new visual
//  language — a result is the same timing screen with the clock stopped. What
//  changes is the emphasis: live leads with the clock and the elimination
//  bubble, a result leads with who won.
//

import SwiftUI

// MARK: - Collapsed

struct SessionResultPill: View {

    let state: SessionResultState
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

    /// Left ear — which session, and that it is over. The chequered square
    /// sits where the live flag dot does, so the two pills read as one family.
    private var leading: some View {
        HStack(spacing: 5) {
            Image(systemName: "flag.checkered")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(F1Theme.inkMuted)

            Text(state.title)
                .font(F1Theme.mono(10, .semibold))
                .foregroundStyle(F1Theme.ink)
                .lineLimit(1)
        }
    }

    /// Right ear — the winner. One name, because that is what fits and what
    /// anyone would ask.
    @ViewBuilder
    private var trailing: some View {
        if let winner = state.entries.first {
            HStack(spacing: 5) {
                Capsule()
                    .fill(winner.teamColor)
                    .frame(width: 2.5, height: 9)

                Text(winner.code)
                    .font(F1Theme.mono(10, .semibold))
                    .foregroundStyle(F1Theme.ink)

                Text(winner.leaderLabel)
                    .font(F1Theme.mono(7, .medium))
                    .tracking(0.6)
                    .foregroundStyle(F1Theme.inkMuted)
            }
            .transition(.f1Row)
        } else {
            Text("—")
                .font(F1Theme.mono(10))
                .foregroundStyle(F1Theme.inkMuted)
        }
    }
}

// MARK: - Expanded

/// A finished session on the same terminal screen as a live one.
///
/// Deliberately the same layout rather than a second visual language: a
/// result *is* a timing screen with the clock stopped. Three things change —
/// the badge reads FINISHED in muted grey, the header's right-hand slot goes
/// back to the Figma's own "next event" countdown, and there is no drop zone
/// to alternate to because the eliminating is over.
struct SessionResultPanel: View {

    let state: SessionResultState

    /// Which binding is on stage. An ended session alternates its
    /// classification with the lap chart; see `NotchViewModel.alternateView`.
    var tableView: TerminalTableView = .standings

    /// Lights out, for the footer.
    let raceStart: Date?

    /// Championship round, shown under the mark.
    var round: Int? = nil

    var animating: Bool

    /// Raised while the pointer is over the scrolling list.
    var onListHover: ((Bool) -> Void)? = nil

    var body: some View {
        Group {
            if animating, state.next != nil {
                // Re-render each minute so an hours-and-minutes countdown does
                // not sit stale for as long as the island is open.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    panel(now: context.date)
                }
            } else {
                panel(now: .now)
            }
        }
    }

    private func panel(now: Date) -> some View {
        TerminalPanel(
            status: status(now: now),
            positionHeader: .header("POS"),
            rows: rows,
            traces: tableView == .chart ? state.traces : nil,
            round: round,
            onListHover: onListHover,
            tableID: tableView.rawValue,
            footer: TerminalFooter.raceDetails(raceStart)
        )
    }

    /// What is on track next. A result with nothing after it reads as the
    /// weekend being over, which on a Friday afternoon it very much is not —
    /// so the fallback names how long ago this one ended rather than going
    /// blank.
    private func status(now: Date) -> TerminalStatus {
        let finished = "\(state.segment.kindLabel) · FINISHED"
        guard let next = state.next else {
            return TerminalStatus(
                state: finished, value: "CLASSIFIED", tint: F1Theme.Terminal.muted
            )
        }
        return .countdown("\(finished) · \(next.label) IN", until: next.start, now: now)
    }

    /// Sectors come from `/v1/laps`, which keeps them after the flag — see
    /// `SessionResultState.init(…laps:)`. They fall back to dashes if that
    /// fetch failed, which is why the panel does not assume they are there.
    private var rows: [TerminalRowModel] {
        let bests = state.bestSectors
        return state.entries.map { entry in
            TerminalRowModel(
                entry: entry,
                focused: entry.position == 1,
                bestSectors: bests
            )
        }
    }
}

// MARK: - Previews
//
// SYNTHETIC — see QualifyingPreviewData.swift.

#Preview("Result pill") {
    VStack(spacing: 14) {
        ForEach(SessionResultState.previewAll, id: \.name) { item in
            SessionResultPill(
                state: item.state,
                earWidth: NotchMetrics.liveEarWidth,
                notchWidth: 185,
                height: 32
            )
            .frame(width: 185 + NotchMetrics.liveEarWidth * 2)
            .background(.black)
        }
    }
    .padding(24)
    .background(.black)
}

#Preview("Result panel") {
    SessionResultPanel(
        state: SessionResultState.previewQualifying,
        raceStart: Date().addingTimeInterval(180_000),
        animating: false
    )
    .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
    .background(F1Theme.Terminal.screen)
}
