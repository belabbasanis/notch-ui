//
//  OpenF1.swift
//
//  Wire types for the OpenF1 API, and the derivation that turns them into a
//  `SessionState`.
//
//  This file is shared by `ReplayFeed` and any future `LiveFeed`. That is the
//  point: the replay fixture stores each endpoint's response exactly as
//  returned, so both paths run this same code. Anything reshaped at download
//  time would be work the live path never does, and the two would drift.
//
//  Source: https://openf1.org — CC BY-NC-SA 4.0. Unofficial; not associated
//  with Formula 1. Attribution belongs in anything shipped.
//

import Foundation
import SwiftUI
import os

private let log = Logger(subsystem: "island-f1", category: "openf1")

// MARK: - Wire types

struct OpenF1Driver: Decodable {
    let driver_number: Int
    let name_acronym: String
    let first_name: String?
    let last_name: String?
    let team_name: String?
    /// Six hex digits, no leading `#`.
    let team_colour: String?
}

struct OpenF1RaceControl: Decodable {
    let date: Date
    let category: String
    let flag: String?
    let scope: String?
    let message: String
    /// 1, 2 or 3 during qualifying. Null on messages that aren't phase-scoped,
    /// such as stewards' notes. Supplied by the API — not inferred from text.
    let qualifying_phase: Int?
}

struct OpenF1Position: Decodable {
    let date: Date
    let driver_number: Int
    let position: Int
}

struct OpenF1Lap: Decodable {
    let date_start: Date?
    let driver_number: Int
    /// Null for laps that were never completed.
    let lap_duration: Double?
    let is_pit_out_lap: Bool?

    /// Sector splits, in seconds. Null individually — a lap abandoned in S2
    /// still has a recorded S1 — so they are decoded as three optionals
    /// rather than as a group.
    let duration_sector_1: Double?
    let duration_sector_2: Double?
    let duration_sector_3: Double?

    var sectors: [Double?] { [duration_sector_1, duration_sector_2, duration_sector_3] }
}

/// One car-telemetry sample. ~3.8 Hz per driver.
///
/// Only `speed` is decoded of the endpoint's several channels — throttle,
/// brake, DRS, gear and rpm are all there, but the delta chart integrates
/// speed to distance and needs nothing else.
struct OpenF1CarData: Decodable {
    let date: Date
    let driver_number: Int
    /// km/h. Null on dropped samples.
    let speed: Int?
}

struct OpenF1Session: Decodable {
    let session_key: Int
    let session_name: String
    /// "Practice" / "Qualifying" / "Race". More reliable than the name:
    /// "Sprint Qualifying" is typed Qualifying, "Sprint" is typed Race.
    let session_type: String?
    let date_start: Date
    let date_end: Date?
    let circuit_short_name: String?
    let country_name: String?
    let year: Int?
    let meeting_key: Int?

    var isQualifying: Bool {
        let name = session_name.lowercased()
        return name.contains("qualifying") || name.contains("shootout")
    }

    /// Practice and qualifying have a lap-time grid. A race does not.
    var isLiveable: Bool {
        SessionType.from(type: session_type, name: session_name) != .race
    }
}

/// The whole recorded session, as written by `scripts/fetch-quali-fixture.mjs`.
struct QualifyingFixture: Decodable {
    struct Session: Decodable {
        let key: Int
        let circuit: String
        let year: Int
        let dateStart: Date
        let dateEnd: Date
    }

    let session: Session
    let drivers: [OpenF1Driver]
    let raceControl: [OpenF1RaceControl]
    let position: [OpenF1Position]
    let laps: [OpenF1Lap]
}
// MARK: - Session profile

/// Which family of session this is. Decides how the timeline finds its
/// windows: qualifying splits into three phases, everything else is one.
enum SessionType: Equatable {
    case practice
    case qualifying
    case race

    /// `session_type` is the field to trust — OpenF1 tags "Sprint Qualifying"
    /// as Qualifying and "Sprint" as Race, which name-matching gets wrong in
    /// both directions. The name is only a fallback.
    static func from(type: String?, name: String) -> Self {
        switch type?.lowercased() {
        case "practice":   return .practice
        case "qualifying": return .qualifying
        case "race":       return .race
        default: break
        }
        let n = name.lowercased()
        if n.contains("qualifying") || n.contains("shootout") { return .qualifying }
        if n.contains("practice") { return .practice }
        return .race
    }
}

/// Everything the timeline needs to know about *which* session it is deriving,
/// as opposed to what happened during it.
struct SessionProfile: Equatable {
    let name: String
    let type: SessionType

    /// Only meaningful when `type == .qualifying`.
    let qualifyingKind: QualifyingKind

    /// The calendar's bounds. A practice session's clock runs for 60 minutes
    /// because the FIA scheduled 60 minutes, not because practice has a
    /// format-defined length the way a qualifying segment does — so for those
    /// the length has to come from the calendar entry.
    let scheduledStart: Date?
    let scheduledEnd: Date?

    init(
        name: String,
        type: SessionType,
        qualifyingKind: QualifyingKind = .grandPrix,
        scheduledStart: Date? = nil,
        scheduledEnd: Date? = nil
    ) {
        self.name = name
        self.type = type
        self.qualifyingKind = qualifyingKind
        self.scheduledStart = scheduledStart
        self.scheduledEnd = scheduledEnd
    }

    init(session: OpenF1Session) {
        self.init(
            name: session.session_name,
            type: .from(type: session.session_type, name: session.session_name),
            qualifyingKind: .from(sessionName: session.session_name),
            scheduledStart: session.date_start,
            scheduledEnd: session.date_end
        )
    }

    /// The bundled replay fixture: Zandvoort 2025 Grand Prix qualifying.
    static let grandPrixQualifying = SessionProfile(name: "Qualifying", type: .qualifying)

    var scheduledLength: TimeInterval? {
        guard let scheduledStart, let scheduledEnd else { return nil }
        let length = scheduledEnd.timeIntervalSince(scheduledStart)
        return length > 0 ? length : nil
    }

    /// Timing-screen label for a non-qualifying session: `Practice 1` → `FP1`.
    var shortName: String {
        let n = name.lowercased()
        if n.hasPrefix("practice"), let digit = name.last, digit.isNumber {
            return "FP\(digit)"
        }
        return name
    }

    /// Compact name for the session *as a whole*, which is what a finished
    /// session is. Labelling a qualifying result `SQ3` is wrong twice over:
    /// the result spans all three segments, and the ear has no room for
    /// "SPRINT QUALIFYING".
    var resultLabel: String {
        switch type {
        case .practice:   return shortName
        case .qualifying: return qualifyingKind == .sprint ? "SQ" : "QUALI"
        case .race:       return shortName.uppercased()
        }
    }

    /// The segment this session shows. Qualifying needs the phase; nothing
    /// else has one.
    func segment(_ phase: QualifyingPhase? = nil) -> SessionSegment {
        switch type {
        case .qualifying: return .qualifying(phase ?? .q1, qualifyingKind)
        case .practice:   return .practice(shortName)
        case .race:       return .race(shortName)
        }
    }
}

// MARK: - Timeline

/// Indexed session data with the derivation from a timestamp to a rendered
/// state. Built once; queried every tick.
struct QualifyingTimeline {

    struct SegmentWindow {
        let segment: SessionSegment
        let start: Date
        let end: Date
        /// Intervals during which the session was red-flagged, and the clock
        /// therefore stopped.
        let stoppages: [(start: Date, end: Date)]
        /// Set while a phase is still running — a scheduled green length
        /// instead of an unknown end instant.
        let scheduledGreenDuration: TimeInterval?

        /// Clock duration. Recorded sessions measure wall time minus stoppages;
        /// open sessions use the scheduled green length.
        var greenDuration: TimeInterval {
            if let scheduledGreenDuration { return scheduledGreenDuration }
            let stopped = stoppages.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            return end.timeIntervalSince(start) - stopped
        }

        /// The qualifying phase, where there is one.
        var phase: QualifyingPhase? {
            if case .qualifying(let phase, _) = segment { return phase }
            return nil
        }
    }

    let circuit: String
    let profile: SessionProfile
    let phases: [SegmentWindow]
    let format: QualifyingFormat
    private let drivers: [Int: OpenF1Driver]
    private let positions: [OpenF1Position]
    private let laps: [OpenF1Lap]
    private let flagEvents: [(date: Date, flag: TrackFlag)]

    var start: Date { phases.first?.start ?? .distantPast }
    var end: Date { phases.last?.end ?? .distantFuture }

    // MARK: Build

    init(fixture: QualifyingFixture) {
        self.init(
            circuit: fixture.session.circuit,
            profile: .grandPrixQualifying,
            drivers: fixture.drivers,
            raceControl: fixture.raceControl,
            position: fixture.position,
            laps: fixture.laps,
            now: fixture.session.dateEnd,
            live: false
        )
    }

    /// Accumulated OpenF1 records — used by `LiveFeed` after each poll.
    init(
        circuit: String,
        profile: SessionProfile = .grandPrixQualifying,
        drivers: [OpenF1Driver],
        raceControl: [OpenF1RaceControl],
        position: [OpenF1Position],
        laps: [OpenF1Lap],
        now: Date = .now,
        live: Bool
    ) {
        self.circuit = circuit
        self.profile = profile
        self.drivers = Dictionary(
            drivers.map { ($0.driver_number, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        self.positions = position.sorted { $0.date < $1.date }
        self.laps = laps

        flagEvents = Self.flagEvents(from: raceControl)

        switch profile.type {
        case .qualifying:
            phases = live
                ? Self.liveWindows(from: raceControl, now: now, profile: profile)
                : Self.windows(from: raceControl, profile: profile)
        case .practice, .race:
            // No `qualifying_phase` on these records at all — one window from
            // the green light to the chequered flag.
            phases = Self.singleWindow(
                from: raceControl, now: now, profile: profile, live: live
            )
        }

        format = Self.deriveFormat(laps: laps, phases: phases)
    }

    private static func flagEvents(
        from records: [OpenF1RaceControl]
    ) -> [(date: Date, flag: TrackFlag)] {
        records
            .filter { $0.category == "Flag" && $0.scope == "Track" }
            .compactMap { record in
                guard let raw = record.flag, let flag = TrackFlag(rawValue: raw) else { return nil }
                return (record.date, flag)
            }
            .sorted { $0.date < $1.date }
    }

    /// Red-flag stoppages between two instants. Each RED is closed by the next
    /// GREEN; an unclosed RED runs to the horizon.
    private static func stoppages(
        in records: [OpenF1RaceControl],
        from start: Date,
        to horizon: Date
    ) -> [(start: Date, end: Date)] {
        var result: [(start: Date, end: Date)] = []
        var redAt: Date?

        for record in records
            .filter({ $0.category == "Flag" && $0.date >= start && $0.date <= horizon })
            .sorted(by: { $0.date < $1.date })
        {
            switch record.flag {
            case "RED" where redAt == nil:
                redAt = record.date
            case "GREEN":
                if let from = redAt {
                    result.append((from, record.date))
                    redAt = nil
                }
            default:
                break
            }
        }
        if let from = redAt { result.append((from, horizon)) }
        return result
    }

    /// Phase boundaries come from `SessionStatus` records, which the API tags
    /// with `qualifying_phase` directly. No parsing of message text.
    private static func windows(
        from records: [OpenF1RaceControl],
        profile: SessionProfile
    ) -> [SegmentWindow] {
        var result: [SegmentWindow] = []

        for raw in [1, 2, 3] {
            guard let phase = QualifyingPhase(rawValue: raw) else { continue }

            let statuses = records
                .filter { $0.qualifying_phase == raw && $0.category == "SessionStatus" }
                .sorted { $0.date < $1.date }

            guard
                let start = statuses.first(where: { $0.message.isSessionStarted })?.date,
                let end = statuses.first(where: { $0.message.isSessionFinished })?.date
            else { continue }

            result.append(
                SegmentWindow(
                    segment: profile.segment(phase),
                    start: start,
                    end: end,
                    stoppages: stoppages(in: records, from: start, to: end),
                    scheduledGreenDuration: nil
                )
            )
        }

        return result
    }

    /// Live path: a phase with STARTED but no FINISHED stays open until the
    /// chequered falls; open red stoppages run to `now`.
    private static func liveWindows(
        from records: [OpenF1RaceControl],
        now: Date,
        profile: SessionProfile
    ) -> [SegmentWindow] {
        var result: [SegmentWindow] = []

        for raw in [1, 2, 3] {
            guard let phase = QualifyingPhase(rawValue: raw) else { continue }

            let statuses = records
                .filter { $0.qualifying_phase == raw && $0.category == "SessionStatus" }
                .sorted { $0.date < $1.date }

            guard let start = statuses.first(where: { $0.message.isSessionStarted })?.date
            else { continue }

            let finished = statuses.first(where: { $0.message.isSessionFinished })?.date
            let segment = profile.segment(phase)

            result.append(
                SegmentWindow(
                    segment: segment,
                    start: start,
                    end: finished ?? .distantFuture,
                    stoppages: stoppages(
                        in: records, from: start, to: finished ?? now
                    ),
                    scheduledGreenDuration: finished == nil
                        ? segment.scheduledGreenDuration
                        : nil
                )
            )
        }

        // Fallback for a qualifying session OpenF1 has not tagged with
        // `qualifying_phase` yet: one window, labelled Q1.
        if result.isEmpty {
            result = singleWindow(from: records, now: now, profile: profile, live: true)
        }

        // Deliberately NO further fallback. Opening a window at the earliest
        // race-control record is wrong: OpenF1 emits stewards' notes and
        // weather bulletins 14-58 minutes before SESSION STARTED (measured
        // across Zandvoort/Spa/Shanghai 2025), so that fallback put the notch
        // live up to an hour early, with a clock already counting down through
        // a session that had not begun and an order carried over from the
        // previous session. No SESSION STARTED means nothing is running.
        return result
    }

    /// Practice and race sessions, and any qualifying session whose phases are
    /// not tagged yet: a single window from the green light to the flag.
    private static func singleWindow(
        from records: [OpenF1RaceControl],
        now: Date,
        profile: SessionProfile,
        live: Bool
    ) -> [SegmentWindow] {
        let statuses = records
            .filter { $0.category == "SessionStatus" }
            .sorted { $0.date < $1.date }

        guard let start = statuses.first(where: { $0.message.isSessionStarted })?.date
        else { return [] }

        let finished = statuses.first(where: { $0.message.isSessionFinished })?.date
        let segment = profile.segment()

        // An open session's length comes from the calendar. A qualifying
        // session that landed here has no calendar length worth trusting
        // (the entry covers all three segments plus the breaks), so it falls
        // back to the format's own first-segment length.
        let scheduled: TimeInterval?
        if finished != nil {
            scheduled = nil
        } else if profile.type == .qualifying {
            scheduled = segment.scheduledGreenDuration
                ?? profile.qualifyingKind.scheduledGreenDuration(.q1)
        } else {
            scheduled = profile.scheduledLength
        }

        return [
            SegmentWindow(
                segment: profile.type == .qualifying
                    ? profile.segment(.q1)
                    : segment,
                start: start,
                end: finished ?? (live ? .distantFuture : (profile.scheduledEnd ?? now)),
                stoppages: stoppages(in: records, from: start, to: finished ?? now),
                scheduledGreenDuration: scheduled
            )
        ]
    }

    /// How many cars survived each phase, measured rather than assumed.
    ///
    /// The count of distinct drivers who set a timed lap in Q2 is exactly the
    /// number who advanced from Q1.
    private static func deriveFormat(
        laps: [OpenF1Lap],
        phases: [SegmentWindow]
    ) -> QualifyingFormat {
        /// Nil while the phase is still open. Counting participants mid-phase
        /// measures "who has set a lap so far", not "who advanced" — three
        /// minutes into a live Q2 that reads as a cut of 4, and the bubble
        /// would be drawn at the wrong position for the rest of the segment.
        func participants(in window: SegmentWindow) -> Int? {
            guard window.scheduledGreenDuration == nil, window.end != .distantFuture else {
                return nil
            }
            return Set(
                laps
                    .filter { lap in
                        guard let date = lap.date_start, lap.lap_duration != nil else { return false }
                        return date >= window.start && date <= window.end
                    }
                    .map(\.driver_number)
            ).count
        }

        var format = QualifyingFormat.assumed

        if let q2 = phases.first(where: { $0.phase == .q2 }) {
            if let measured = participants(in: q2), measured > 0 {
                if measured != format.advancingFromQ1 {
                    log.notice(
                        """
                        Q1 cut measured as \(measured), not the assumed \
                        \(format.advancingFromQ1). Using the measurement.
                        """
                    )
                }
                format.advancingFromQ1 = measured
            }
        }

        if let q3 = phases.first(where: { $0.phase == .q3 }) {
            if let measured = participants(in: q3), measured > 0 {
                if measured != format.advancingFromQ2 {
                    log.notice(
                        """
                        Q2 cut measured as \(measured), not the assumed \
                        \(format.advancingFromQ2). Using the measurement.
                        """
                    )
                }
                format.advancingFromQ2 = measured
            }
        }

        return format
    }

    // MARK: Query

    /// The rendered state at an instant, or nil if the session is between
    /// phases or not running at all.
    func state(at date: Date) -> SessionState? {
        guard let window = phases.first(where: { date >= $0.start && date <= $0.end }) else {
            return nil
        }

        let flag = flag(at: date)

        return SessionState(
            segment: window.segment,
            clock: clock(at: date, in: window, flag: flag),
            flag: flag,
            format: format,
            order: order(at: date, in: window),
            circuitName: circuit
        )
    }

    private func flag(at date: Date) -> TrackFlag {
        flagEvents.last(where: { $0.date <= date })?.flag ?? .green
    }

    /// Time remaining, counting only green-flag time.
    ///
    /// A red flag freezes the clock. Deriving the countdown from the phase
    /// start alone would keep it ticking through a stoppage and show a
    /// confidently wrong number, which is worse than showing nothing.
    private func clock(
        at date: Date,
        in window: SegmentWindow,
        flag: TrackFlag
    ) -> SessionClock {
        let stoppedSoFar = window.stoppages.reduce(0.0) { total, stoppage in
            guard stoppage.start < date else { return total }
            return total + min(date, stoppage.end).timeIntervalSince(stoppage.start)
        }

        let greenElapsed = date.timeIntervalSince(window.start) - stoppedSoFar

        // Quantised to whole seconds, which is the resolution the clock is
        // displayed at. Left raw, `remaining` differs on every query, so two
        // states a few milliseconds apart never compare equal — the feed's
        // change-dedupe never fires and the view model runs a fresh phase
        // animation transaction two or three times a second for a readout
        // that only changes once a second.
        return SessionClock(
            remaining: max(0, (window.greenDuration - greenElapsed).rounded()),
            running: !flag.stopsClock
        )
    }

    /// The timing screen order. `position` records already reflect the
    /// classification the FIA is showing, including deleted laps, so the order
    /// is taken from there rather than recomputed from lap times.
    private func order(at date: Date, in window: SegmentWindow) -> [SessionEntry] {
        var latest: [Int: Int] = [:]
        for record in positions {
            guard record.date <= date else { break }   // positions are sorted
            latest[record.driver_number] = record.position
        }

        // Best lap in this window so far. Pit-out laps are excluded: they are
        // not representative and would show as a driver's "best" early on.
        //
        // Sectors are accumulated in the same sweep but tracked SEPARATELY
        // from the best lap: a driver's fastest S2 is very often set on a lap
        // that was ruined elsewhere and never became their best, and the
        // timing screen shows the fastest sector regardless. Taking the
        // sectors off the best lap instead would mean the session's purple S2
        // is usually not on the sheet at all.
        var best: [Int: TimeInterval] = [:]
        var bestSectors: [Int: [TimeInterval?]] = [:]
        for lap in laps {
            guard
                let start = lap.date_start,
                lap.is_pit_out_lap != true,
                start >= window.start, start <= date
            else { continue }

            var driverSectors = bestSectors[lap.driver_number] ?? [nil, nil, nil]
            for (index, sector) in lap.sectors.enumerated() {
                guard let sector, sector > 0 else { continue }
                if let existing = driverSectors[index], existing <= sector { continue }
                driverSectors[index] = sector
            }
            bestSectors[lap.driver_number] = driverSectors

            guard let duration = lap.lap_duration else { continue }
            if let existing = best[lap.driver_number], existing <= duration { continue }
            best[lap.driver_number] = duration
        }

        let pole = best.values.min()

        return latest
            .sorted { $0.value < $1.value }
            .map { number, position in
                let driver = drivers[number]
                let lap = best[number]

                return SessionEntry(
                    position: position,
                    driverNumber: number,
                    code: driver?.name_acronym ?? "—",
                    last: driver?.last_name ?? "Car \(number)",
                    teamColor: Color(hex: driver?.team_colour.map { "#\($0)" } ?? "#71717a"),
                    team: driver?.team_name?.shortTeamName ?? "",
                    bestLap: lap,
                    gap: lap.flatMap { value in pole.map { value - $0 } },
                    sectors: bestSectors[number] ?? [nil, nil, nil],
                    leaderLabel: window.segment.leaderLabel
                )
            }
    }
}

private extension String {
    var isSessionStarted: Bool {
        let u = uppercased()
        return u.contains("STARTED") && !u.contains("NOT STARTED")
    }

    var isSessionFinished: Bool {
        let u = uppercased()
        return u.contains("FINISHED") || u.contains("ABORTED")
    }
}
