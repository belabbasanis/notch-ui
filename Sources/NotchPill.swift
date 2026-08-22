//
//  NotchPill.swift
//
//  The collapsed island: what the notch shows at rest.
//
//  From Figma `1043:7010`, which is the bare notch outline — the frame carries
//  no content, so the composition here comes from the brief that goes with it:
//  the F1 mark on one side, the leader on the other, the same in qualifying and
//  in a race.
//
//  Nothing can be drawn over the physical cutout, so both halves live in the
//  strips either side of it. Those strips are zero-width on a real notch until
//  `NotchViewModel.collapsedSize` widens them.
//

import SwiftUI

struct NotchPill: View {

    /// What sits in the right ear.
    enum Trailing: Equatable {
        /// A classified or running order — the leader's code and position.
        case leader(position: Int, code: String, teamColor: Color)
        /// Nothing is running; count down to whatever is next instead. A
        /// leaderboard with no session behind it would be inventing a result.
        case countdown(Date)
        /// No session, no calendar entry.
        case idle(String)
    }

    let trailing: Trailing

    /// Width of one ear.
    let earWidth: CGFloat
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            // Padding INSIDE the frame, not outside it. Applied outside, the
            // two ears add 20pt the pill does not have and the trailing code
            // gets truncated — `RUS` renders as `RU`.
            F1Mark(height: markHeight)
                .padding(.leading, 10)
                .frame(width: earWidth, alignment: .leading)

            Spacer(minLength: notchWidth)

            trailingContent
                .padding(.trailing, 10)
                .frame(width: earWidth, alignment: .trailing)
        }
        .frame(height: height)
    }

    /// The mark scales with the pill so it reads the same on a 32pt hardware
    /// notch and on the 32pt fallback used on external displays.
    private var markHeight: CGFloat { min(height * 0.5, 16) }

    @ViewBuilder
    private var trailingContent: some View {
        switch trailing {
        case .leader(let position, let code, let teamColor):
            HStack(spacing: 5) {
                // The livery bar, the one piece of colour in the resting
                // state — it identifies the leader before the code is read.
                Capsule()
                    .fill(teamColor)
                    .frame(width: 2.5, height: markHeight * 0.62)

                Text("P\(position)")
                    .font(F1Theme.Terminal.mono(9.5, .medium))
                    .foregroundStyle(F1Theme.Terminal.muted)

                Text(code)
                    .font(F1Theme.Terminal.mono(9.5, .bold))
                    .foregroundStyle(F1Theme.Terminal.text)
            }
            .transition(.f1Row)

        case .countdown(let date):
            Countdown(to: date, ticking: true)

        case .idle(let label):
            Text(label)
                .font(F1Theme.Terminal.mono(9.5, .medium))
                .foregroundStyle(F1Theme.Terminal.muted)
        }
    }
}

// MARK: - Previews

#Preview("Pill states") {
    VStack(spacing: 14) {
        ForEach(
            [
                NotchPill.Trailing.leader(position: 1, code: "RUS", teamColor: Color(hex: "#00c7ab")),
                .countdown(Date().addingTimeInterval(180_000)),
                .idle("NED"),
            ],
            id: \.self
        ) { item in
            NotchPill(
                trailing: item,
                earWidth: NotchMetrics.liveEarWidth,
                notchWidth: 185,
                height: 32
            )
            .frame(width: 185 + NotchMetrics.liveEarWidth * 2)
            .background(Color.black)
            .clipShape(NotchShape(topRadius: 6, bottomRadius: 14))
        }
    }
    .padding(30)
    .background(Color.gray.opacity(0.35))
}

extension NotchPill.Trailing: Hashable {
    static func == (a: Self, b: Self) -> Bool { String(describing: a) == String(describing: b) }
    func hash(into hasher: inout Hasher) { hasher.combine(String(describing: self)) }
}
