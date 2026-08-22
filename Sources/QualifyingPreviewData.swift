//
//  QualifyingPreviewData.swift
//
//  SYNTHETIC qualifying states, for previews and for the debug demo menu.
//
//  ------------------------------------------------------------------------
//  THE LAP TIMES AND THE ORDER IN THIS FILE ARE INVENTED.
//
//  Driver codes, surnames and team colours are real — they come from Grid
//  Atlas' `lib/standings.ts`. Everything time-related is made up: it exists so
//  the layouts can be looked at without a network connection or a downloaded
//  fixture, and it must never be presented as a result.
//
//  Anything claiming to be actual session data comes from `ReplayFeed` (a
//  recorded session) or a live feed. Not from here.
//  ------------------------------------------------------------------------
//

import SwiftUI

extension SessionState {

    /// The 2026 grid, in championship order, with real codes and liveries.
    private static let grid: [
        (code: String, last: String, number: Int, color: String, team: String)
    ] = [
        ("ANT", "Antonelli", 12, "#00c7ab", "MERCEDES"),  ("RUS", "Russell", 63, "#00c7ab", "MERCEDES"),
        ("HAM", "Hamilton", 44, "#e8002d", "FERRARI"),    ("LEC", "Leclerc", 16, "#e8002d", "FERRARI"),
        ("NOR", "Norris", 4, "#ff8000", "MCLAREN"),       ("PIA", "Piastri", 81, "#ff8000", "MCLAREN"),
        ("VER", "Verstappen", 1, "#3671c6", "RED BULL"),  ("HAD", "Hadjar", 6, "#3671c6", "RED BULL"),
        ("LAW", "Lawson", 30, "#6692ff", "RACING BULLS"), ("LIN", "Lindblad", 37, "#6692ff", "RACING BULLS"),
        ("GAS", "Gasly", 10, "#ff5fa8", "ALPINE"),        ("COL", "Colapinto", 43, "#ff5fa8", "ALPINE"),
        ("BEA", "Bearman", 87, "#9aa1a8", "HAAS"),        ("OCO", "Ocon", 31, "#9aa1a8", "HAAS"),
        ("BOR", "Bortoleto", 5, "#5c6166", "AUDI"),       ("HUL", "Hulkenberg", 27, "#5c6166", "AUDI"),
        ("SAI", "Sainz", 55, "#40b7ff", "WILLIAMS"),      ("ALB", "Albon", 23, "#40b7ff", "WILLIAMS"),
        ("ALO", "Alonso", 14, "#229971", "ASTON MARTIN"), ("STR", "Stroll", 18, "#229971", "ASTON MARTIN"),
        ("BOT", "Bottas", 77, "#1c1c1e", "CADILLAC"),     ("PER", "Perez", 11, "#1c1c1e", "CADILLAC"),
    ]

    /// SYNTHETIC sector splits, so the SEC columns and their purple chips can
    /// be looked at without a feed.
    ///
    /// The leader's three are the Figma's own numbers. Everyone else's are the
    /// leader's plus a share of their deficit, with the share rotating by
    /// driver so the loss does not always fall in the same sector — under a
    /// fixed split every sector column is a perfectly sorted copy of the gap
    /// column, which is not what a timing screen has ever looked like.
    static func previewSectors(index: Int, gap: TimeInterval) -> [TimeInterval?] {
        let base: [TimeInterval] = [21.082, 26.491, 19.340]
        let split: [[Double]] = [
            [0.30, 0.45, 0.25],
            [0.55, 0.20, 0.25],
            [0.25, 0.35, 0.40],
        ]
        var sectors = zip(base, split[index % split.count]).map { $0 + gap * $1 }

        // P2 holds the session-best S2 without holding pole — the case the
        // purple chip exists for, and the one the Figma frame shows.
        if index == 1 { sectors[1] = base[1] - 0.080 }

        return sectors.map { Optional($0) }
    }

    /// Build a full synthetic order. Gaps fan out from an invented pole time
    /// with a slightly widening spread, which is roughly how a real sheet
    /// looks and — more importantly — gives the number columns realistic
    /// widths to be laid out against.
    static func previewOrder(count: Int, poleLap: TimeInterval) -> [SessionEntry] {
        (0..<min(count, grid.count)).map { index in
            let car = grid[index]
            let gap = index == 0 ? 0 : Double(index) * 0.087 + Double(index * index) * 0.006

            return SessionEntry(
                position: index + 1,
                driverNumber: car.number,
                code: car.code,
                last: car.last,
                teamColor: Color(hex: car.color),
                team: car.team,
                bestLap: poleLap + gap,
                gap: gap,
                sectors: previewSectors(index: index, gap: gap)
            )
        }
    }

    /// Mid-Q1, clock running, twenty-two cars, the cut at P16.
    static let previewQ1 = SessionState(
        segment: .qualifying(.q1, .grandPrix),
        clock: SessionClock(remaining: 251, running: true),
        flag: .green,
        format: .assumed,
        order: previewOrder(count: 22, poleLap: 68.964),
        circuitName: "Zandvoort"
    )

    /// The last seconds of Q1 — the case the layout is really designed for.
    static let previewQ1Closing = SessionState(
        segment: .qualifying(.q1, .grandPrix),
        clock: SessionClock(remaining: 12, running: true),
        flag: .green,
        format: .assumed,
        order: previewOrder(count: 22, poleLap: 68.964),
        circuitName: "Zandvoort"
    )

    /// Red flag. The clock is frozen and everything that depends on it turns.
    static let previewRedFlag = SessionState(
        segment: .qualifying(.q1, .grandPrix),
        clock: SessionClock(remaining: 494, running: false),
        flag: .red,
        format: .assumed,
        order: previewOrder(count: 22, poleLap: 68.964),
        circuitName: "Zandvoort"
    )

    /// Q2, cut at P10.
    static let previewQ2 = SessionState(
        segment: .qualifying(.q2, .grandPrix),
        clock: SessionClock(remaining: 388, running: true),
        flag: .green,
        format: .assumed,
        order: previewOrder(count: 15, poleLap: 68.412),
        circuitName: "Zandvoort"
    )

    /// Q3 — nobody can be eliminated, so the pill falls back to pole.
    static let previewQ3 = SessionState(
        segment: .qualifying(.q3, .grandPrix),
        clock: SessionClock(remaining: 96, running: true),
        flag: .green,
        format: .assumed,
        order: previewOrder(count: 10, poleLap: 68.104),
        circuitName: "Zandvoort"
    )

    /// Free practice — no elimination cut, so the pill falls back to the
    /// leader and the panel drops its cut line. Same layout, no new views.
    static let previewPractice = SessionState(
        segment: .practice("FP1"),
        clock: SessionClock(remaining: 1_334, running: true),
        flag: .green,
        format: .assumed,
        order: previewOrder(count: 22, poleLap: 70.114),
        circuitName: "Zandvoort"
    )

    /// Every state worth looking at, for the debug menu.
    static let previewAll: [(name: String, state: SessionState)] = [
        ("FP1 · running", previewPractice),
        ("Q1 · running", previewQ1),
        ("Q1 · final seconds", previewQ1Closing),
        ("Q1 · red flag", previewRedFlag),
        ("Q2 · cut at P10", previewQ2),
        ("Q3 · pole fight", previewQ3),
    ]
}

// MARK: - Result previews

extension SessionResultState {

    /// SYNTHETIC. Built from the same invented order as the live previews, so
    /// the two layouts can be compared side by side without a network.
    private static func synthetic(
        segment: SessionSegment,
        count: Int,
        leader: TimeInterval,
        finishedAgo: TimeInterval
    ) -> SessionResultState {
        let order = SessionState.previewOrder(count: count, poleLap: leader)
        let isRace = segment.isRace
        let label = segment.leaderLabel
        let title: String
        switch segment {
        case .race(let name):       title = name.uppercased()
        case .qualifying(_, let k): title = k == .sprint ? "SQ" : "QUALI"
        case .practice(let name):   title = name
        }

        return SessionResultState(
            segment: segment,
            circuitName: "Zandvoort",
            title: title,
            finishedAt: Date().addingTimeInterval(-finishedAgo),
            entries: order.map { entry in
                SessionEntry(
                    position: entry.position,
                    driverNumber: entry.driverNumber,
                    code: entry.code,
                    last: entry.last,
                    teamColor: entry.teamColor,
                    team: entry.team,
                    bestLap: entry.bestLap,
                    gap: entry.gap,
                    // A classification carries no sectors, so the preview
                    // must not either — the SEC columns are dashes here for
                    // the same reason they are in the real result panel.
                    sectors: [nil, nil, nil],
                    gapOverride: nil,
                    isTotalTime: isRace,
                    leaderLabel: label
                )
            },
            next: NextSession(label: "SPRINT", start: Date().addingTimeInterval(61_000))
        )
    }

    static let previewPractice = synthetic(
        segment: .practice("FP1"), count: 22, leader: 70.114, finishedAgo: 3_600
    )

    static let previewQualifying = synthetic(
        segment: .qualifying(.q3, .sprint), count: 22, leader: 71.567, finishedAgo: 5_400
    )

    static let previewAll: [(name: String, state: SessionResultState)] = [
        ("FP1 · result", previewPractice),
        ("Sprint Quali · result", previewQualifying),
    ]
}
