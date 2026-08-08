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

extension QualifyingState {

    /// The 2026 grid, in championship order, with real codes and liveries.
    private static let grid: [(code: String, last: String, number: Int, color: String)] = [
        ("ANT", "Antonelli", 12, "#00c7ab"), ("RUS", "Russell", 63, "#00c7ab"),
        ("HAM", "Hamilton", 44, "#e8002d"), ("LEC", "Leclerc", 16, "#e8002d"),
        ("NOR", "Norris", 4, "#ff8000"),    ("PIA", "Piastri", 81, "#ff8000"),
        ("VER", "Verstappen", 1, "#3671c6"), ("HAD", "Hadjar", 6, "#3671c6"),
        ("LAW", "Lawson", 30, "#6692ff"),   ("LIN", "Lindblad", 37, "#6692ff"),
        ("GAS", "Gasly", 10, "#ff5fa8"),    ("COL", "Colapinto", 43, "#ff5fa8"),
        ("BEA", "Bearman", 87, "#9aa1a8"),  ("OCO", "Ocon", 31, "#9aa1a8"),
        ("BOR", "Bortoleto", 5, "#5c6166"), ("HUL", "Hulkenberg", 27, "#5c6166"),
        ("SAI", "Sainz", 55, "#40b7ff"),    ("ALB", "Albon", 23, "#40b7ff"),
        ("ALO", "Alonso", 14, "#229971"),   ("STR", "Stroll", 18, "#229971"),
        ("BOT", "Bottas", 77, "#1c1c1e"),   ("PER", "Perez", 11, "#1c1c1e"),
    ]

    /// Build a full synthetic order. Gaps fan out from an invented pole time
    /// with a slightly widening spread, which is roughly how a real sheet
    /// looks and — more importantly — gives the number columns realistic
    /// widths to be laid out against.
    private static func syntheticOrder(count: Int, poleLap: TimeInterval) -> [QualifyingEntry] {
        (0..<min(count, grid.count)).map { index in
            let car = grid[index]
            let gap = index == 0 ? 0 : Double(index) * 0.087 + Double(index * index) * 0.006

            return QualifyingEntry(
                position: index + 1,
                driverNumber: car.number,
                code: car.code,
                last: car.last,
                teamColor: Color(hex: car.color),
                bestLap: poleLap + gap,
                gap: gap
            )
        }
    }

    /// Mid-Q1, clock running, twenty-two cars, the cut at P15.
    static let previewQ1 = QualifyingState(
        phase: .q1,
        clock: SessionClock(remaining: 251, running: true),
        flag: .green,
        format: .assumed,
        order: syntheticOrder(count: 22, poleLap: 68.964),
        circuitName: "Zandvoort"
    )

    /// The last seconds of Q1 — the case the layout is really designed for.
    static let previewQ1Closing = QualifyingState(
        phase: .q1,
        clock: SessionClock(remaining: 12, running: true),
        flag: .green,
        format: .assumed,
        order: syntheticOrder(count: 22, poleLap: 68.964),
        circuitName: "Zandvoort"
    )

    /// Red flag. The clock is frozen and everything that depends on it turns.
    static let previewRedFlag = QualifyingState(
        phase: .q1,
        clock: SessionClock(remaining: 494, running: false),
        flag: .red,
        format: .assumed,
        order: syntheticOrder(count: 22, poleLap: 68.964),
        circuitName: "Zandvoort"
    )

    /// Q2, cut at P10.
    static let previewQ2 = QualifyingState(
        phase: .q2,
        clock: SessionClock(remaining: 388, running: true),
        flag: .green,
        format: .assumed,
        order: syntheticOrder(count: 15, poleLap: 68.412),
        circuitName: "Zandvoort"
    )

    /// Q3 — nobody can be eliminated, so the pill falls back to pole.
    static let previewQ3 = QualifyingState(
        phase: .q3,
        clock: SessionClock(remaining: 96, running: true),
        flag: .green,
        format: .assumed,
        order: syntheticOrder(count: 10, poleLap: 68.104),
        circuitName: "Zandvoort"
    )

    /// Every state worth looking at, for the debug menu.
    static let previewAll: [(name: String, state: QualifyingState)] = [
        ("Q1 · running", previewQ1),
        ("Q1 · final seconds", previewQ1Closing),
        ("Q1 · red flag", previewRedFlag),
        ("Q2 · cut at P10", previewQ2),
        ("Q3 · pole fight", previewQ3),
    ]
}
