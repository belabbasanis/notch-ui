//
//  RacePanel.swift
//
//  What the notch shows when it is open: the circuit on the left, the race
//  identity and championship top three on the right.
//
//  A note on what "leading" means here. Grid Atlas has no live timing data and
//  none was invented for this. The three names are the drivers' championship
//  top three as of the last completed round, and the panel labels them that
//  way. They are not live race positions.
//

import SwiftUI

struct RacePanel: View {

    let data: NotchData
    /// Passed down so the trace clock stops while the notch is closed.
    var animating: Bool

    var body: some View {
        // Table leads, circuit trails. The names and times are what gets
        // read; the trace is identity, and identity belongs where the eye
        // lands last.
        HStack(alignment: .top, spacing: PanelLayout.columnGap) {
            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 8)
                leaders
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            CircuitTrace(pathData: data.circuit.path, animating: animating)
                .frame(width: 118, height: 118)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("ROUND \(data.race.round)")
                    .font(F1Theme.mono(9, .medium))
                    .tracking(0.8)
                    .foregroundStyle(F1Theme.inkMuted)

                if data.race.sprint {
                    Text("SPRINT")
                        .font(F1Theme.mono(9, .semibold))
                        .tracking(0.8)
                        .foregroundStyle(F1Theme.f1)
                }

                Spacer(minLength: 0)

                if let start = data.race.raceStartUtc {
                    Countdown(to: start, ticking: animating)
                }
            }

            HStack(spacing: 6) {
                Text(data.race.flag)
                    .font(.system(size: 13))
                Text(data.race.name)
                    .font(F1Theme.ui(15, .semibold))
                    .foregroundStyle(F1Theme.ink)
                    .lineLimit(1)
            }

            Text("\(data.race.circuitName) · \(data.race.laps) laps")
                .font(F1Theme.ui(10))
                .foregroundStyle(F1Theme.inkMuted)
                .lineLimit(1)
        }
    }

    // MARK: - Leaders

    private var leaders: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("CHAMPIONSHIP · AFTER ROUND \(data.standingsAfterRound)")
                .font(F1Theme.mono(8, .medium))
                .tracking(0.7)
                .foregroundStyle(F1Theme.inkMuted.opacity(0.7))
                .padding(.bottom, 1)

            ForEach(Array(data.leaders.enumerated()), id: \.element.id) { index, leader in
                LeaderRow(leader: leader)
                    .transition(.f1Row)
                    // Staggered so the rows arrive in order rather than as a
                    // block. Matches AnimatedGroup's behaviour in the web app.
                    .animation(
                        F1Theme.spring.delay(Double(index) * F1Theme.rowStagger),
                        value: animating
                    )
            }
        }
    }
}

// MARK: - Row

/// One driver. Mirrors the standings table row in Grid Atlas: position, team
/// colour, name, points — points right-aligned and monospaced so the column
/// stays put as the numbers change.
struct LeaderRow: View {

    let leader: Leader

    var body: some View {
        HStack(spacing: 8) {
            Text("\(leader.position)")
                .font(F1Theme.mono(10, .medium))
                .foregroundStyle(F1Theme.inkMuted)
                .frame(width: 9, alignment: .trailing)

            // Team livery, straight from lib/standings.ts so the two apps
            // cannot disagree about a colour.
            Capsule()
                .fill(leader.color)
                .frame(width: 2.5, height: 13)

            Text(leader.last)
                .font(F1Theme.ui(12, .medium))
                .foregroundStyle(F1Theme.ink)
                .lineLimit(1)

            Text(leader.code)
                .font(F1Theme.mono(9))
                .foregroundStyle(F1Theme.inkMuted.opacity(0.8))

            Spacer(minLength: 4)

            Text("\(leader.points)")
                .font(F1Theme.mono(12, .semibold))
                .foregroundStyle(F1Theme.ink)
                .contentTransition(.numericText())
        }
    }
}

// MARK: - Countdown

/// Time to lights out. Coarse on purpose — a notch that is mostly closed does
/// not need seconds, and ticking once a minute keeps a resident app cheap.
struct Countdown: View {

    let to: Date
    var ticking: Bool

    var body: some View {
        Group {
            if ticking {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    label(from: context.date)
                }
            } else {
                label(from: .now)
            }
        }
    }

    private func label(from now: Date) -> some View {
        Text(text(from: now))
            .font(F1Theme.mono(10, .medium))
            .foregroundStyle(F1Theme.ink)
            .contentTransition(.numericText())
    }

    private func text(from now: Date) -> String {
        let remaining = to.timeIntervalSince(now)
        guard remaining > 0 else { return "LIVE" }

        let days = Int(remaining) / 86_400
        let hours = (Int(remaining) % 86_400) / 3_600
        let minutes = (Int(remaining) % 3_600) / 60

        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

#Preview {
    RacePanel(data: .load(), animating: true)
        .padding(20)
        .frame(width: 520, height: 180)
        .background(Color.black)
}
