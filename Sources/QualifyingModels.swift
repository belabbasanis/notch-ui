//
//  QualifyingModels.swift
//
//  The view-facing model of a qualifying session. Nothing in here knows where
//  the data came from — `ReplayFeed` and a future `LiveFeed` both produce
//  exactly this.
//

import SwiftUI

// MARK: - Phase

enum QualifyingPhase: Int, Comparable, CustomStringConvertible {
    case q1 = 1, q2 = 2, q3 = 3

    var description: String { "Q\(rawValue)" }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

// MARK: - Format

/// How many cars survive each phase.
///
/// UNCONFIRMED FOR 2026. The long-standing format is a 20-car grid cut to 15
/// and then 10. The 2026 grid is 22 cars, and whether the cuts moved with it
/// is not something this project has a source for.
///
/// So this is data, not a constant: `ReplayFeed` derives the real values from
/// its fixture by counting who actually set a lap in each phase, and asserts
/// them against these defaults. If they disagree, the fixture wins and the
/// mismatch is logged — better a noisy log than a bubble drawn at the wrong
/// position for a whole session.
struct QualifyingFormat: Equatable {
    var advancingFromQ1: Int = 15
    var advancingFromQ2: Int = 10

    static let assumed = QualifyingFormat()

    /// Positions at or below this survive the phase. Nil in Q3, where nobody
    /// is eliminated.
    func cut(for phase: QualifyingPhase) -> Int? {
        switch phase {
        case .q1: return advancingFromQ1
        case .q2: return advancingFromQ2
        case .q3: return nil
        }
    }
}

// MARK: - Flags

enum TrackFlag: String, Equatable {
    case green = "GREEN"
    case yellow = "YELLOW"
    case doubleYellow = "DOUBLE YELLOW"
    case red = "RED"
    case chequered = "CHEQUERED"
    case clear = "CLEAR"

    var color: Color {
        switch self {
        case .green, .clear: return Color(hex: "#22c55e")
        case .yellow, .doubleYellow: return Color(hex: "#facc15")
        case .red: return F1Theme.f1
        case .chequered: return F1Theme.ink
        }
    }

    /// A red flag stops the session clock. Anything else leaves it running.
    var stopsClock: Bool { self == .red }
}

// MARK: - Clock

/// Time remaining in the current phase.
///
/// `running` is the load-bearing field. Under a red flag the clock is frozen,
/// and a countdown derived purely from the phase start would keep ticking down
/// and show a confidently wrong number — worse than showing nothing. So the
/// clock is only advanced while the feed says the session is green.
struct SessionClock: Equatable {
    var remaining: TimeInterval
    var running: Bool

    var text: String {
        guard remaining > 0 else { return "0:00" }
        let total = Int(remaining.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Entry

/// One driver on the timing screen.
struct QualifyingEntry: Identifiable, Equatable {
    let position: Int
    let driverNumber: Int
    let code: String
    let last: String
    let teamColor: Color

    /// Best lap in the current phase. Nil until they set one.
    let bestLap: TimeInterval?

    /// Gap to the phase leader. Zero for the leader, nil with no lap set.
    let gap: TimeInterval?

    var id: Int { driverNumber }

    var lapText: String {
        guard let bestLap else { return "—" }
        let minutes = Int(bestLap) / 60
        let seconds = bestLap - Double(minutes * 60)
        return String(format: "%d:%06.3f", minutes, seconds)
    }

    var gapText: String {
        guard let gap else { return "—" }
        guard gap > 0 else { return "POLE" }
        return String(format: "+%.3f", gap)
    }
}

// MARK: - State

/// Everything the notch needs to render a live qualifying session.
struct QualifyingState: Equatable {
    let phase: QualifyingPhase
    let clock: SessionClock
    let flag: TrackFlag
    let format: QualifyingFormat

    /// Full order, position 1 first.
    let order: [QualifyingEntry]

    /// Circuit and race identity, so the panel can label itself without
    /// reaching back into the dormant data.
    let circuitName: String

    /// Positions at or below the cut survive.
    var cut: Int? { format.cut(for: phase) }

    /// The two drivers straddling the elimination line: last surviving, first
    /// eliminated. This is where the tension in Q1 and Q2 actually is — the
    /// leader is rarely the interesting number.
    ///
    /// Nil in Q3, where nobody is eliminated.
    var bubble: (safe: QualifyingEntry, out: QualifyingEntry)? {
        guard let cut else { return nil }
        guard let safe = order.first(where: { $0.position == cut }),
              let out = order.first(where: { $0.position == cut + 1 })
        else { return nil }
        return (safe, out)
    }

    /// What the collapsed pill shows on the right. The bubble pair while
    /// anyone can still be eliminated, the leader once nobody can.
    var headline: (leading: QualifyingEntry, trailing: QualifyingEntry?)? {
        if let bubble { return (bubble.safe, bubble.out) }
        guard let leader = order.first else { return nil }
        return (leader, nil)
    }

    func isEliminated(_ entry: QualifyingEntry) -> Bool {
        guard let cut else { return false }
        return entry.position > cut
    }
}
