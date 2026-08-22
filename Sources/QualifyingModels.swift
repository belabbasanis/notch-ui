//
//  QualifyingModels.swift
//
//  The view-facing model of a qualifying session. Nothing in here knows where
//  the data came from — `ReplayFeed` and `LiveFeed` both produce exactly this.
//

import SwiftUI

// MARK: - Phase

enum QualifyingPhase: Int, Comparable, CustomStringConvertible {
    case q1 = 1, q2 = 2, q3 = 3

    var description: String { "Q\(rawValue)" }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

}

// MARK: - Kind

/// Which qualifying session this is. The two formats do NOT share segment
/// lengths, and getting it wrong is not cosmetic: a sprint session driven by
/// the Grand Prix numbers reads 18:00 at the green light and still claims six
/// minutes remaining when the chequered flag falls.
///
/// Verified against OpenF1 for Shanghai/Miami/Spa 2025 (12/10/8) and
/// Zandvoort 2025 qualifying (18/15/12).
enum QualifyingKind: Equatable {
    /// Q1 18 / Q2 15 / Q3 12.
    case grandPrix
    /// SQ1 12 / SQ2 10 / SQ3 8.
    case sprint

    /// FIA scheduled green-flag duration per segment. Used by the live feed
    /// when a phase has started but not yet finished, so there is no recorded
    /// end instant to measure against.
    func scheduledGreenDuration(_ phase: QualifyingPhase) -> TimeInterval {
        switch (self, phase) {
        case (.grandPrix, .q1): return 18 * 60
        case (.grandPrix, .q2): return 15 * 60
        case (.grandPrix, .q3): return 12 * 60
        case (.sprint, .q1):    return 12 * 60
        case (.sprint, .q2):    return 10 * 60
        case (.sprint, .q3):    return 8 * 60
        }
    }

    /// Timing-screen label: `Q1` or `SQ1`.
    func label(_ phase: QualifyingPhase) -> String {
        self == .sprint ? "S\(phase.description)" : phase.description
    }

    /// Read from an OpenF1 `session_name` — "Sprint Qualifying" / "Sprint
    /// Shootout" are the sprint format; plain "Qualifying" is not.
    static func from(sessionName: String) -> Self {
        let name = sessionName.lowercased()
        return name.contains("sprint") || name.contains("shootout") ? .sprint : .grandPrix
    }
}

// MARK: - Segment

/// What the timing screen is currently showing.
///
/// The notch used to model only qualifying, so a phase was always Q1/Q2/Q3 and
/// a cut always existed. A weekend is mostly not qualifying: three practice
/// sessions, a sprint, a race. Those are the same shape — a label, a clock, an
/// order — differing only in whether anyone gets eliminated at the end, which
/// is exactly what Q3 already modelled as "no cut". So they share one type
/// rather than growing a parallel set of states and a parallel set of views.
enum SessionSegment: Equatable {
    /// A qualifying segment: `Q1`…`Q3`, or `SQ1`…`SQ3` on a sprint weekend.
    case qualifying(QualifyingPhase, QualifyingKind)

    /// A timed practice session, named as the calendar names it (`FP1`).
    case practice(String)

    /// A race. Ordered by track position, not by best lap.
    case race(String)

    var label: String {
        switch self {
        case .qualifying(let phase, let kind): return kind.label(phase)
        case .practice(let name), .race(let name): return name.uppercased()
        }
    }

    /// Whether anyone is eliminated at the end of this segment. Only Q1 and Q2.
    var eliminates: Bool {
        if case .qualifying(let phase, _) = self { return phase != .q3 }
        return false
    }

    /// Green time the format fixes in advance. Nil means the length is a
    /// property of this particular session, not of the format, and has to come
    /// from the calendar (a practice session is 60 minutes because the FIA
    /// scheduled it so, not because practice is 60 minutes).
    var scheduledGreenDuration: TimeInterval? {
        if case .qualifying(let phase, let kind) = self {
            return kind.scheduledGreenDuration(phase)
        }
        return nil
    }

    /// What the leader's gap column reads. `POLE` is only true in qualifying:
    /// on a practice sheet the fastest car has not won anything, and on a race
    /// result it has won the race.
    var leaderLabel: String {
        switch self {
        case .race:       return "WINNER"
        case .qualifying: return "POLE"
        case .practice:   return "FASTEST"
        }
    }

    /// The badge beside the circuit name on the terminal screen. Names the
    /// *session*, not the segment — the segment (`SQ1`) is carried by the
    /// clock label on the other side of the header, so repeating it here
    /// would spend the widest slot in the header on a duplicate.
    var kindLabel: String {
        switch self {
        case .qualifying(_, .sprint):    return "SPRINT QUALI"
        case .qualifying(_, .grandPrix): return "QUALIFYING"
        case .practice:                  return "PRACTICE"
        case .race(let name):            return name.uppercased()
        }
    }

    /// Ordering rule. Races classify by track position; everything else by
    /// best lap, which is what the order endpoint already reflects.
    var isRace: Bool {
        if case .race = self { return true }
        return false
    }
}

// MARK: - Format

/// How many cars survive each phase.
///
/// CONFIRMED FOR 2026: 22 cars cut to 16, then to 10. Measured from OpenF1
/// `session_result` across Spielberg, Silverstone (both qualifying and sprint
/// qualifying), Spa and the Hungaroring — every one of them 22 → 16 → 10. The
/// long-standing 20-car format was 15 then 10, and defaulting to it drew the
/// Q1 bubble at P15/P16 when the cut is really P16/P17: wrong for the whole of
/// Q1, which is the segment the layout exists for.
///
/// Still data rather than a constant, because the value is season-dependent
/// and the notch should not need a rebuild when it moves. `QualifyingTimeline`
/// derives it from a finished phase — the count of distinct drivers who set a
/// timed lap in Q2 is exactly the number who survived Q1 — and logs a notice
/// when the measurement disagrees with these defaults. The measurement wins.
struct QualifyingFormat: Equatable {
    var advancingFromQ1: Int = 16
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

    /// `51M 49S`, per Figma `1059:4122` — not `51:49`. A bare colon-clock
    /// reads as a stopwatch; the unit letters say "time left in this segment",
    /// and they match the header's countdown directly beside it.
    var text: String {
        guard remaining > 0 else { return "0S" }
        let total = Int(remaining.rounded())
        let minutes = total / 60
        let seconds = total % 60
        return minutes > 0 ? String(format: "%dM %02dS", minutes, seconds) : "\(seconds)S"
    }

    /// How the countdown reads as it runs out.
    ///
    /// A stopped clock is red at any remaining value, because a frozen
    /// readout that still looks healthy is worse than no readout — that is
    /// what `running` exists to say. Otherwise it escalates: green, amber
    /// under a minute, red under fifteen seconds.
    var tint: Color {
        guard running else { return F1Theme.Terminal.live }
        if remaining <= 15 { return F1Theme.Terminal.live }
        if remaining <= 60 { return TrackFlag.yellow.color }
        return F1Theme.Terminal.ok
    }

    /// The final ten seconds of a running segment, when each tick pulses.
    var isFinalCountdown: Bool { running && remaining > 0 && remaining <= 10 }
}

// MARK: - Entry

/// One driver on the timing screen.
struct SessionEntry: Identifiable, Equatable {
    let position: Int
    let driverNumber: Int
    let code: String
    let last: String
    let teamColor: Color

    /// Constructor, already shortened for the TEAM column — see
    /// `String.shortTeamName`. Empty when the feed did not name one.
    var team: String = ""

    /// Best lap in the current phase. Nil until they set one.
    let bestLap: TimeInterval?

    /// Gap to the phase leader. Zero for the leader, nil with no lap set.
    let gap: TimeInterval?

    /// Personal-best sector times for this segment, S1 / S2 / S3. Nil in a
    /// sector the driver has not set a clean time in yet.
    ///
    /// Personal *best* rather than "the sectors of their best lap", which is
    /// the broadcast convention and the only definition under which the purple
    /// chip is guaranteed to appear: a session-best sector is very often set
    /// on a lap that was aborted or ruined elsewhere, so keying the display to
    /// best-lap sectors means the fastest S2 of the session is frequently not
    /// on the screen at all, and no row is ever purple.
    var sectors: [TimeInterval?] = [nil, nil, nil]

    /// Classification text that is not a time gap: `+1 LAP`, `DNF`, `DSQ`.
    /// Only a finished race produces these; live timing always has a gap.
    var gapOverride: String? = nil

    /// A race classification is a total elapsed time, not a lap time, and
    /// wants hours. Defaulted so the live path is untouched.
    var isTotalTime: Bool = false

    /// Label for the leader's own gap column. `POLE` reads wrong on a race
    /// result and on a practice sheet.
    var leaderLabel: String = "POLE"

    var id: Int { driverNumber }

    var lapText: String {
        guard let bestLap else { return "—" }
        if isTotalTime {
            let total = Int(bestLap)
            let fraction = bestLap - Double(total)
            return String(
                format: "%d:%02d:%02d.%03d",
                total / 3600, (total % 3600) / 60, total % 60,
                Int((fraction * 1000).rounded())
            )
        }
        let minutes = Int(bestLap) / 60
        let seconds = bestLap - Double(minutes * 60)
        return String(format: "%d:%06.3f", minutes, seconds)
    }

    /// One sector, formatted as the timing screen shows it: seconds to three
    /// places, no minutes — no F1 sector has ever taken one.
    func sectorText(_ index: Int) -> String {
        guard sectors.indices.contains(index), let value = sectors[index] else { return "—" }
        return String(format: "%.3f", value)
    }

    var gapText: String {
        if let gapOverride { return gapOverride }
        guard let gap else { return "—" }
        guard gap > 0 else { return leaderLabel }
        return String(format: "+%.3f", gap)
    }
}

// MARK: - State

/// Everything the notch needs to render a live qualifying session.
struct SessionState: Equatable {
    let segment: SessionSegment
    let clock: SessionClock
    let flag: TrackFlag
    let format: QualifyingFormat

    /// Full order, position 1 first.
    let order: [SessionEntry]

    /// Circuit and race identity, so the panel can label itself without
    /// reaching back into the dormant data.
    let circuitName: String

    /// What the pill and the panel header print for the current segment.
    var phaseLabel: String { segment.label }

    /// Positions at or below the cut survive. Nil whenever nobody can be
    /// eliminated — Q3, and every practice and race session.
    var cut: Int? {
        guard case .qualifying(let phase, _) = segment else { return nil }
        return format.cut(for: phase)
    }

    /// The two drivers straddling the elimination line: last surviving, first
    /// eliminated. This is where the tension in Q1 and Q2 actually is — the
    /// leader is rarely the interesting number.
    ///
    /// Nil in Q3, where nobody is eliminated.
    var bubble: (safe: SessionEntry, out: SessionEntry)? {
        guard let cut else { return nil }
        guard let safe = order.first(where: { $0.position == cut }),
              let out = order.first(where: { $0.position == cut + 1 })
        else { return nil }
        return (safe, out)
    }

    /// What the collapsed pill shows on the right. The bubble pair while
    /// anyone can still be eliminated, the leader once nobody can.
    var headline: (leading: SessionEntry, trailing: SessionEntry?)? {
        if let bubble { return (bubble.safe, bubble.out) }
        guard let leader = order.first else { return nil }
        return (leader, nil)
    }

    /// Fastest sector time anyone has set in this segment, S1 / S2 / S3.
    /// A row whose own sector equals one of these wears the purple chip.
    ///
    /// Computed rather than stored so it cannot fall out of step with `order`
    /// — the two are updated on every poll, and a stored copy that missed one
    /// would leave the purple chip on a driver who had just been beaten.
    var bestSectors: [TimeInterval?] {
        (0..<3).map { index in
            order.compactMap { entry in
                entry.sectors.indices.contains(index) ? entry.sectors[index] : nil
            }.min()
        }
    }

    func isEliminated(_ entry: SessionEntry) -> Bool {
        guard let cut else { return false }
        return entry.position > cut
    }
}

// MARK: - Team names

extension String {

    /// Trims a constructor's entered name down to something that fits the
    /// TEAM column, which `TerminalLayout.columns` sizes for 12 glyphs.
    ///
    /// OpenF1 returns the full registered entrant name — "Red Bull Racing",
    /// "Haas F1 Team" — which overruns the column and gets truncated at an
    /// arbitrary point, so "RED BULL RACI". The suffixes stripped here are
    /// the ones that carry no information once you already know the sheet is
    /// a Formula 1 timing screen.
    var shortTeamName: String {
        var name = uppercased()
        for suffix in [" FORMULA 1 TEAM", " F1 TEAM", " RACING TEAM", " RACING"] {
            if name.hasSuffix(suffix) && name.count > suffix.count {
                name = String(name.dropLast(suffix.count))
            }
        }
        return name.count > 12 ? String(name.prefix(12)) : name
    }
}
