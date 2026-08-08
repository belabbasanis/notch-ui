//
//  OpenF1.swift
//
//  Wire types for the OpenF1 API, and the derivation that turns them into a
//  `QualifyingState`.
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

// MARK: - Timeline

/// Indexed session data with the derivation from a timestamp to a rendered
/// state. Built once; queried every tick.
struct QualifyingTimeline {

    struct PhaseWindow {
        let phase: QualifyingPhase
        let start: Date
        let end: Date
        /// Intervals during which the session was red-flagged, and the clock
        /// therefore stopped.
        let stoppages: [(start: Date, end: Date)]

        /// Clock duration, with any stoppage removed. For a recorded session
        /// this is measured; a live session would use the format default,
        /// since the end is not yet known.
        var greenDuration: TimeInterval {
            let stopped = stoppages.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            return end.timeIntervalSince(start) - stopped
        }
    }

    let circuit: String
    let phases: [PhaseWindow]
    let format: QualifyingFormat
    private let drivers: [Int: OpenF1Driver]
    private let positions: [OpenF1Position]
    private let laps: [OpenF1Lap]
    private let flagEvents: [(date: Date, flag: TrackFlag)]

    var start: Date { phases.first?.start ?? .distantPast }
    var end: Date { phases.last?.end ?? .distantFuture }

    // MARK: Build

    init(fixture: QualifyingFixture) {
        circuit = fixture.session.circuit
        drivers = Dictionary(
            fixture.drivers.map { ($0.driver_number, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        positions = fixture.position.sorted { $0.date < $1.date }
        laps = fixture.laps

        // Track-wide flags only. Sector yellows are constant noise during
        // qualifying and say nothing about the session clock.
        flagEvents = fixture.raceControl
            .filter { $0.category == "Flag" && $0.scope == "Track" }
            .compactMap { record in
                guard let raw = record.flag, let flag = TrackFlag(rawValue: raw) else { return nil }
                return (record.date, flag)
            }
            .sorted { $0.date < $1.date }

        phases = Self.windows(from: fixture.raceControl)
        format = Self.deriveFormat(laps: fixture.laps, phases: phases)
    }

    /// Phase boundaries come from `SessionStatus` records, which the API tags
    /// with `qualifying_phase` directly. No parsing of message text.
    private static func windows(from records: [OpenF1RaceControl]) -> [PhaseWindow] {
        var result: [PhaseWindow] = []

        for raw in [1, 2, 3] {
            guard let phase = QualifyingPhase(rawValue: raw) else { continue }

            let statuses = records
                .filter { $0.qualifying_phase == raw && $0.category == "SessionStatus" }
                .sorted { $0.date < $1.date }

            guard
                let start = statuses.first(where: { $0.message == "SESSION STARTED" })?.date,
                let end = statuses.first(where: { $0.message == "SESSION FINISHED" })?.date
            else { continue }

            // Red-flag stoppages inside this phase. Each RED is closed by the
            // next GREEN; an unclosed RED runs to the end of the phase.
            var stoppages: [(start: Date, end: Date)] = []
            var redAt: Date?

            for record in records
                .filter({ $0.category == "Flag" && $0.date >= start && $0.date <= end })
                .sorted(by: { $0.date < $1.date })
            {
                switch record.flag {
                case "RED" where redAt == nil:
                    redAt = record.date
                case "GREEN":
                    if let from = redAt {
                        stoppages.append((from, record.date))
                        redAt = nil
                    }
                default:
                    break
                }
            }
            if let from = redAt { stoppages.append((from, end)) }

            result.append(PhaseWindow(phase: phase, start: start, end: end, stoppages: stoppages))
        }

        return result
    }

    /// How many cars survived each phase, measured rather than assumed.
    ///
    /// The count of distinct drivers who set a timed lap in Q2 is exactly the
    /// number who advanced from Q1. That sidesteps having to know the 2026
    /// regulations for a 22-car grid.
    private static func deriveFormat(
        laps: [OpenF1Lap],
        phases: [PhaseWindow]
    ) -> QualifyingFormat {
        func participants(in window: PhaseWindow) -> Int {
            Set(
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
            let measured = participants(in: q2)
            if measured > 0 {
                if measured != format.advancingFromQ1 {
                    log.notice(
                        """
                        Q1 cut measured as \(measured) from the fixture, not the \
                        assumed \(format.advancingFromQ1). Using the measurement.
                        """
                    )
                }
                format.advancingFromQ1 = measured
            }
        }

        if let q3 = phases.first(where: { $0.phase == .q3 }) {
            let measured = participants(in: q3)
            if measured > 0 {
                if measured != format.advancingFromQ2 {
                    log.notice(
                        """
                        Q2 cut measured as \(measured) from the fixture, not the \
                        assumed \(format.advancingFromQ2). Using the measurement.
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
    func state(at date: Date) -> QualifyingState? {
        guard let window = phases.first(where: { date >= $0.start && date <= $0.end }) else {
            return nil
        }

        let flag = flag(at: date)

        return QualifyingState(
            phase: window.phase,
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
        in window: PhaseWindow,
        flag: TrackFlag
    ) -> SessionClock {
        let stoppedSoFar = window.stoppages.reduce(0.0) { total, stoppage in
            guard stoppage.start < date else { return total }
            return total + min(date, stoppage.end).timeIntervalSince(stoppage.start)
        }

        let greenElapsed = date.timeIntervalSince(window.start) - stoppedSoFar

        return SessionClock(
            remaining: max(0, window.greenDuration - greenElapsed),
            running: !flag.stopsClock
        )
    }

    /// The timing screen order. `position` records already reflect the
    /// classification the FIA is showing, including deleted laps, so the order
    /// is taken from there rather than recomputed from lap times.
    private func order(at date: Date, in window: PhaseWindow) -> [QualifyingEntry] {
        var latest: [Int: Int] = [:]
        for record in positions {
            guard record.date <= date else { break }   // positions are sorted
            latest[record.driver_number] = record.position
        }

        // Best lap in this phase so far. Pit-out laps are excluded: they are
        // not representative and would show as a driver's "best" early on.
        var best: [Int: TimeInterval] = [:]
        for lap in laps {
            guard
                let start = lap.date_start,
                let duration = lap.lap_duration,
                lap.is_pit_out_lap != true,
                start >= window.start, start <= date
            else { continue }

            if let existing = best[lap.driver_number], existing <= duration { continue }
            best[lap.driver_number] = duration
        }

        let pole = best.values.min()

        return latest
            .sorted { $0.value < $1.value }
            .map { number, position in
                let driver = drivers[number]
                let lap = best[number]

                return QualifyingEntry(
                    position: position,
                    driverNumber: number,
                    code: driver?.name_acronym ?? "—",
                    last: driver?.last_name ?? "Car \(number)",
                    teamColor: Color(hex: driver?.team_colour.map { "#\($0)" } ?? "#71717a"),
                    bestLap: lap,
                    gap: lap.flatMap { value in pole.map { value - $0 } }
                )
            }
    }
}
