//
//  WeekendFeed.swift
//
//  The supervisor that decides what the notch is looking at.
//
//  `LiveFeed` answers "what is happening in session N". It cannot answer "what
//  should the notch show right now", because most of a race weekend is not
//  inside a session: FP1 ends at 11:30 and the next thing on track is three
//  hours away. The notch used to answer that question with a countdown to
//  Sunday, which meant it showed the future and never the past — you could
//  watch a whole qualifying session and then find the island had nothing to
//  say about it thirty seconds after the flag.
//
//  So this owns the weekend rather than a session:
//
//      a session is running        → attach a LiveFeed, forward its state
//      one finished this weekend   → its classification, until the next starts
//      otherwise                   → dormant, and the countdown takes over
//

import Foundation
import os

private let log = Logger(subsystem: "island-f1", category: "weekend")

@MainActor
final class WeekendFeed: SessionFeed {

    var onChange: ((NotchPhase) -> Void)?

    private let season: Int
    private let race: RaceInfo
    private let client: OpenF1Client

    private var supervisor: Task<Void, Never>?
    private var lastPhase: NotchPhase?

    /// The weekend's sessions, from OpenF1. Refreshed rarely — a calendar does
    /// not move during a session.
    private var sessions: [OpenF1Session] = []
    private var sessionsFetchedAt: Date?

    /// The attached live feed and the session it belongs to.
    private var live: LiveFeed?
    private var liveKey: Int?
    private var liveState: SessionState?

    /// Cached classifications, keyed by session. A finished session's result
    /// does not change, so it is fetched once per session per launch.
    private var results: [Int: SessionResultState] = [:]

    /// How often the supervisor re-evaluates while nothing is live.
    private static let idleInterval: TimeInterval = 20

    /// How often the weekend's session list is refreshed.
    private static let calendarTTL: TimeInterval = 30 * 60

    /// A session counts as running from shortly before its scheduled start
    /// until a little after its scheduled end, which covers a red-flagged
    /// session running long.
    private static let leadIn: TimeInterval = 120
    private static let runOver: TimeInterval = 15 * 60

    /// How long after the weekend's last session the notch keeps showing a
    /// result before falling back to the countdown.
    private static let weekendTail: TimeInterval = 6 * 60 * 60

    init(season: Int, race: RaceInfo, client: OpenF1Client = .shared) {
        self.season = season
        self.race = race
        self.client = client
    }

    // MARK: SessionFeed

    func start() {
        guard supervisor == nil else { return }
        supervisor = Task { [weak self] in
            while !Task.isCancelled {
                await self?.evaluate()
                try? await Task.sleep(for: .seconds(Self.idleInterval))
            }
        }
    }

    func stop() {
        supervisor?.cancel()
        supervisor = nil
        detachLive()
        emit(.dormant)
    }

    // MARK: Supervision

    private func evaluate() async {
        await refreshCalendarIfStale()
        guard !sessions.isEmpty else { return }

        let now = Date()

        if let running = runningSession(at: now), isLiveable(running) {
            await attachLive(to: running)
            if let liveState { emit(.live(liveState)); return }
            // A live feed that has not produced a state yet — an unstarted
            // session, or one we are not entitled to. Fall through to the
            // last result rather than blanking the notch.
        } else {
            detachLive()
        }

        if let state = await lastResult(at: now) {
            emit(.result(state))
        } else {
            emit(.dormant)
        }
    }

    private func refreshCalendarIfStale() async {
        if let sessionsFetchedAt,
           Date().timeIntervalSince(sessionsFetchedAt) < Self.calendarTTL,
           !sessions.isEmpty {
            return
        }
        do {
            sessions = try await client.fetchWeekend(season: season, race: race)
            sessionsFetchedAt = Date()
            log.info("Weekend calendar: \(self.sessions.count) sessions")
        } catch {
            log.error("Weekend calendar failed: \(error.localizedDescription)")
        }
    }

    private func scheduledEnd(of session: OpenF1Session) -> Date {
        session.date_end ?? session.date_start.addingTimeInterval(2 * 60 * 60)
    }

    private func runningSession(at now: Date) -> OpenF1Session? {
        sessions.first { session in
            now >= session.date_start.addingTimeInterval(-Self.leadIn)
                && now <= scheduledEnd(of: session).addingTimeInterval(Self.runOver)
        }
    }

    /// Practice and qualifying get live timing. A race does not: the expanded
    /// panel is built around lap times and an elimination cut, and a race has
    /// neither — it wants a lap counter and intervals, which is its own
    /// layout. Until that exists, a running race shows the last completed
    /// session rather than a countdown that has already expired.
    ///
    /// Live data is also the paid half of OpenF1, so without a sign-in there
    /// is nothing to attach to and the result path is the honest answer.
    private func isLiveable(_ session: OpenF1Session) -> Bool {
        guard OpenF1Auth.shared.isSignedIn else { return false }
        return SessionType.from(type: session.session_type, name: session.session_name) != .race
    }

    // MARK: Live child

    private func attachLive(to session: OpenF1Session) async {
        if liveKey == session.session_key, live != nil { return }

        detachLive()

        let feed = LiveFeed(
            sessionKey: session.session_key,
            circuitName: session.circuit_short_name ?? race.circuitName,
            profile: SessionProfile(session: session),
            sessionEnd: session.date_end
        )
        feed.onChange = { [weak self] phase in
            guard let self else { return }
            // The child's own dormant is not the notch's dormant: between
            // qualifying segments it has nothing, but the notch should hold
            // the last result rather than flashing empty.
            if case .live(let state) = phase {
                self.liveState = state
                self.emit(.live(state))
            } else {
                self.liveState = nil
            }
        }
        live = feed
        liveKey = session.session_key
        liveState = nil
        feed.start()

        log.info(
            "Attached live to \(session.session_key) (\(session.session_name))"
        )
    }

    private func detachLive() {
        guard let live else { return }
        live.onChange = nil
        live.onDetached = nil
        live.stop()
        self.live = nil
        liveKey = nil
        liveState = nil
    }

    // MARK: Results

    /// The classification of the most recent session that has finished, while
    /// the weekend is still on.
    private func lastResult(at now: Date) async -> SessionResultState? {
        guard let first = sessions.first?.date_start,
              let last = sessions.map(scheduledEnd(of:)).max()
        else { return nil }

        // Outside the weekend the countdown is the right thing to show again.
        guard now >= first.addingTimeInterval(-Self.leadIn),
              now <= last.addingTimeInterval(Self.weekendTail)
        else { return nil }

        guard let finished = sessions
            .filter({ scheduledEnd(of: $0) <= now })
            .max(by: { scheduledEnd(of: $0) < scheduledEnd(of: $1) })
        else { return nil }

        if var cached = results[finished.session_key] {
            // The classification is fixed; what comes next is not.
            cached.next = upcoming(after: now)
            return cached
        }

        do {
            async let rows = client.fetchSessionResult(sessionKey: finished.session_key)
            async let drivers = client.fetchDrivers(sessionKey: finished.session_key)
            // Sectors live on /v1/laps, not on session_result. Fetched
            // alongside rather than after, and tolerated failing on its own:
            // an empty SEC column is worth far less than the classification,
            // so it must never be able to take the whole result down with it.
            async let sectorLaps = try? client.fetchLaps(
                sessionKey: finished.session_key, since: nil
            )
            let (results, entrants) = try await (rows, drivers)
            let laps = await sectorLaps ?? []
            guard !results.isEmpty else { return nil }

            let profile = SessionProfile(session: finished)
            var state = SessionResultState(
                segment: profile.segment(.q3),
                circuitName: finished.circuit_short_name ?? race.circuitName,
                title: profile.resultLabel,
                finishedAt: scheduledEnd(of: finished),
                results: results,
                drivers: entrants,
                laps: laps,
                next: upcoming(after: now)
            )
            state.traces = await telemetryTraces(
                sessionKey: finished.session_key, laps: laps, entries: state.entries
            )
            self.results[finished.session_key] = state
            log.info(
                "Result loaded: \(finished.session_name) — \(state.entries.count) cars"
            )
            return state
        } catch {
            log.error("Result fetch failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Speed traces for the top two, for the telemetry comparison.
    ///
    /// One `car_data` request per driver, over that driver's own best lap
    /// only. The endpoint is ~3.8 Hz, so a whole session for a whole field
    /// would be hundreds of thousands of rows; one lap of one driver is ~270.
    ///
    /// Best-effort throughout. Telemetry is the least important thing on the
    /// panel, and a classification that failed to load because a chart could
    /// not would be a bad trade — every failure path returns what it has.
    private func telemetryTraces(
        sessionKey: Int,
        laps: [OpenF1Lap],
        entries: [SessionEntry]
    ) async -> [LapTrace] {
        // Each driver's own quickest lap, which is what a comparison shows.
        var best: [Int: OpenF1Lap] = [:]
        for lap in laps where lap.is_pit_out_lap != true {
            guard let duration = lap.lap_duration, lap.date_start != nil else { continue }
            if let existing = best[lap.driver_number],
               let existingDuration = existing.lap_duration,
               existingDuration <= duration { continue }
            best[lap.driver_number] = lap
        }

        var traces: [LapTrace] = []
        for entry in entries.prefix(2) {
            guard let lap = best[entry.driverNumber],
                  let start = lap.date_start,
                  let duration = lap.lap_duration
            else { continue }

            let data = try? await client.fetchCarData(
                sessionKey: sessionKey,
                driverNumber: entry.driverNumber,
                from: start,
                to: start.addingTimeInterval(duration)
            )
            guard let data, !data.isEmpty else { continue }

            let curve = Telemetry.curve(from: data, lapStart: start, lapDuration: duration)
            let trace = Telemetry.speedTrace(curve)
            guard !trace.isEmpty else { continue }

            traces.append(
                LapTrace(
                    driverNumber: entry.driverNumber,
                    code: entry.code,
                    color: entry.teamColor,
                    lapTime: entry.lapText,
                    sectors: lap.sectors.map { $0 },
                    sectorFractions: Telemetry.sectorFractions(curve, sectors: lap.sectors),
                    speed: trace
                )
            )
        }

        // A comparison needs two laps. One is just a shape.
        guard traces.count == 2 else { return [] }
        log.info("Telemetry loaded: \(traces.map(\.code).joined(separator: " v "))")
        return traces
    }

    /// The next session of the weekend that has not started yet.
    private func upcoming(after now: Date) -> NextSession? {
        guard let session = sessions
            .filter({ $0.date_start > now })
            .min(by: { $0.date_start < $1.date_start })
        else { return nil }

        return NextSession(
            label: SessionProfile(session: session).resultLabel,
            start: session.date_start
        )
    }

    // MARK: Emission

    private func emit(_ phase: NotchPhase) {
        guard phase != lastPhase else { return }
        lastPhase = phase
        onChange?(phase)
    }
}
