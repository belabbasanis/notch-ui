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

    let state: QualifyingState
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

            Text(state.phase.description)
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
                    Text("POLE")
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

// MARK: - Expanded

struct LiveQualifyingPanel: View {

    let state: QualifyingState
    let circuitPath: String
    var animating: Bool

    /// How many rows fit. Enough to show the cut with context either side.
    private let visibleRows = 8

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 8) {
                CircuitTrace(
                    pathData: circuitPath,
                    color: state.flag == .red ? F1Theme.f1 : F1Theme.neon,
                    animating: animating
                )
                .frame(width: 96, height: 96)

                clock
            }

            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 6)
                table
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Clock

    private var clock: some View {
        VStack(spacing: 1) {
            Text(state.clock.text)
                .font(F1Theme.mono(20, .semibold))
                .foregroundStyle(state.clock.running ? F1Theme.ink : F1Theme.f1)
                .contentTransition(.numericText(countsDown: true))

            Text(state.clock.running ? "REMAINING" : "SUSPENDED")
                .font(F1Theme.mono(7, .medium))
                .tracking(0.8)
                .foregroundStyle(F1Theme.inkMuted)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            Text(state.phase.description)
                .font(F1Theme.mono(13, .bold))
                .foregroundStyle(F1Theme.ink)

            Circle()
                .fill(state.flag.color)
                .frame(width: 5, height: 5)

            Text(state.circuitName.uppercased())
                .font(F1Theme.mono(9, .medium))
                .tracking(0.8)
                .foregroundStyle(F1Theme.inkMuted)
                .lineLimit(1)

            Spacer(minLength: 0)

            if let cut = state.cut {
                Text("TOP \(cut) ADVANCE")
                    .font(F1Theme.mono(8, .medium))
                    .tracking(0.6)
                    .foregroundStyle(F1Theme.inkMuted.opacity(0.8))
            }
        }
    }

    // MARK: Table

    private var table: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, entry in
                LiveQualifyingRow(
                    entry: entry,
                    eliminated: state.isEliminated(entry)
                )

                // The elimination line, drawn between the last surviving car
                // and the first eliminated one. This is the whole point of the
                // panel: everything above it is through.
                if let cut = state.cut,
                   entry.position == cut,
                   index < rows.count - 1
                {
                    cutLine
                }
            }
        }
    }

    /// A window around the cut rather than the top N. In Q1 the top eight are
    /// not in danger and nobody is watching them; positions either side of the
    /// line are the entire story.
    private var rows: [QualifyingEntry] {
        guard let cut = state.cut else {
            return Array(state.order.prefix(visibleRows))
        }

        let above = (visibleRows - 1) / 2
        let firstPosition = max(1, cut - above)
        return state.order
            .filter { $0.position >= firstPosition }
            .prefix(visibleRows)
            .map { $0 }
    }

    private var cutLine: some View {
        HStack(spacing: 5) {
            Rectangle()
                .fill(F1Theme.f1)
                .frame(height: 1)

            Text("CUT")
                .font(F1Theme.mono(7, .bold))
                .tracking(0.8)
                .foregroundStyle(F1Theme.f1)
        }
        .padding(.vertical, 2)
        .transition(.opacity)
    }
}

// MARK: - Row

/// One line of the live timing screen.
///
/// Same skeleton as `LeaderRow` in the dormant panel — position, team colour,
/// name — but the trailing number is gap to pole rather than championship
/// points, because during a session that is the only number anyone reads.
struct LiveQualifyingRow: View {

    let entry: QualifyingEntry
    let eliminated: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("\(entry.position)")
                .font(F1Theme.mono(10, .medium))
                .foregroundStyle(F1Theme.inkMuted)
                .frame(width: 14, alignment: .trailing)

            Capsule()
                .fill(entry.teamColor)
                .frame(width: 2.5, height: 11)

            Text(entry.last)
                .font(F1Theme.ui(11, .medium))
                .foregroundStyle(F1Theme.ink)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(entry.gapText)
                .font(F1Theme.mono(10, .medium))
                .foregroundStyle(entry.gap == 0 ? F1Theme.ink : F1Theme.inkMuted)
                .contentTransition(.numericText())
        }
        .padding(.vertical, 1.5)
        // Eliminated cars stay legible but recede. Hiding them would lose the
        // context that makes the cut mean anything.
        .opacity(eliminated ? 0.45 : 1)
        .animation(F1Theme.swap, value: entry.position)
    }
}

// MARK: - Previews
//
// All driven by SYNTHETIC data — see QualifyingPreviewData.swift. Real numbers
// only ever come from a replayed or live feed.

#Preview("Pill — every state") {
    VStack(spacing: 14) {
        ForEach(QualifyingState.previewAll, id: \.name) { item in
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

#Preview("Panel — Q1 final seconds") {
    LiveQualifyingPanel(
        state: .previewQ1Closing,
        circuitPath: NotchData.load().circuit.path,
        animating: true
    )
    .padding(18)
    .frame(width: 520, height: 190)
    .background(Color.black)
}

#Preview("Panel — red flag") {
    LiveQualifyingPanel(
        state: .previewRedFlag,
        circuitPath: NotchData.load().circuit.path,
        animating: true
    )
    .padding(18)
    .frame(width: 520, height: 190)
    .background(Color.black)
}

#Preview("Panel — Q3") {
    LiveQualifyingPanel(
        state: .previewQ3,
        circuitPath: NotchData.load().circuit.path,
        animating: true
    )
    .padding(18)
    .frame(width: 520, height: 190)
    .background(Color.black)
}
