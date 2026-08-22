//
//  LiveFeed.swift
//
//  Polls OpenF1 during qualifying and pushes `NotchPhase` through the same
//  `QualifyingTimeline` derivation as `ReplayFeed`.
//

import Foundation
import os

private let log = Logger(subsystem: "island-f1", category: "live-feed")

// MARK: - Buffer

/// Accumulates OpenF1 records between polls and rebuilds the timeline.
@MainActor
final class LiveSessionBuffer {

    let sessionKey: Int
    let circuitName: String
    let profile: SessionProfile

    private(set) var drivers: [OpenF1Driver] = []
    private(set) var raceControl: [OpenF1RaceControl] = []
    private(set) var position: [OpenF1Position] = []
    private(set) var laps: [OpenF1Lap] = []

    private var latestRaceControl: Date?
    private var latestPosition: Date?
    private var latestLap: Date?

    init(sessionKey: Int, circuitName: String, profile: SessionProfile) {
        self.sessionKey = sessionKey
        self.circuitName = circuitName
        self.profile = profile
    }

    func replaceDrivers(_ incoming: [OpenF1Driver]) {
        guard !incoming.isEmpty else { return }
        drivers = incoming
    }

    func mergeRaceControl(_ incoming: [OpenF1RaceControl]) {
        guard !incoming.isEmpty else { return }
        raceControl = Self.mergeRaceControl(raceControl, incoming)
        latestRaceControl = raceControl.last?.date
    }

    func mergePosition(_ incoming: [OpenF1Position]) {
        guard !incoming.isEmpty else { return }
        position = Self.mergePosition(position, incoming)
        latestPosition = position.last?.date
    }

    func mergeLaps(_ incoming: [OpenF1Lap]) {
        guard !incoming.isEmpty else { return }
        laps = Self.mergeLaps(laps, incoming)
        latestLap = laps.compactMap(\.date_start).max()
    }

    var raceControlSince: Date? { latestRaceControl }
    var positionSince: Date? { latestPosition }
    var lapsSince: Date? { latestLap }

    func timeline(now: Date = .now) -> QualifyingTimeline {
        QualifyingTimeline(
            circuit: circuitName,
            profile: profile,
            drivers: drivers,
            raceControl: raceControl,
            position: position,
            laps: laps,
            now: now,
            live: true
        )
    }

    private static func mergeRaceControl(
        _ existing: [OpenF1RaceControl],
        _ incoming: [OpenF1RaceControl]
    ) -> [OpenF1RaceControl] {
        var seen = Set<String>()
        return (existing + incoming)
            .sorted { $0.date < $1.date }
            .filter { record in
                let key = "\(record.date.timeIntervalSince1970)-\(record.category)-\(record.message)-\(record.qualifying_phase ?? 0)"
                return seen.insert(key).inserted
            }
    }

    private static func mergePosition(
        _ existing: [OpenF1Position],
        _ incoming: [OpenF1Position]
    ) -> [OpenF1Position] {
        var seen = Set<String>()
        return (existing + incoming)
            .sorted { $0.date < $1.date }
            .filter { record in
                let key = "\(record.date.timeIntervalSince1970)-\(record.driver_number)"
                return seen.insert(key).inserted
            }
    }

    private static func mergeLaps(
        _ existing: [OpenF1Lap],
        _ incoming: [OpenF1Lap]
    ) -> [OpenF1Lap] {
        var seen = Set<String>()
        return (existing + incoming)
            .sorted {
                let l = $0.date_start ?? .distantPast
                let r = $1.date_start ?? .distantPast
                if l != r { return l < r }
                return $0.driver_number < $1.driver_number
            }
            .filter { lap in
                let stamp = lap.date_start?.timeIntervalSince1970 ?? 0
                let key = "\(stamp)-\(lap.driver_number)-\(lap.lap_duration ?? 0)"
                return seen.insert(key).inserted
            }
    }
}

// MARK: - Feed

@MainActor
final class LiveFeed: SessionFeed {

    /// How wall-clock time maps onto session time.
    enum Clock {
        /// A session happening now. Session time is wall time.
        case realtime

        /// A completed session pushed through the live code path at real
        /// speed. Without this the debug "historical" feed was inert: it
        /// polled a 2025 session and then asked the timeline for the state at
        /// `Date()`, which lands outside every phase window, so the notch sat
        /// dormant and the whole validation path proved nothing.
        case rehearsal
    }

    var onChange: ((NotchPhase) -> Void)?
    /// Called when the feed stops itself (auth failure, task cancel).
    var onDetached: (() -> Void)?

    private let client: OpenF1Client
    private let buffer: LiveSessionBuffer
    private let requiresAuth: Bool

    /// Scheduled end of the session, from the OpenF1 session record. The feed
    /// retires itself once it is comfortably past — otherwise it polls three
    /// endpoints every two seconds forever after the chequered flag, and the
    /// next session can never be resolved because one is still attached.
    private let sessionEnd: Date?

    private let clock: Clock

    /// Wall-clock → session-time offset. Always zero for `.realtime`; pinned
    /// on the first poll for `.rehearsal`.
    private var timeShift: TimeInterval = 0

    private var pollTask: Task<Void, Never>?
    private var tickTimer: Timer?
    private var lastPhase: NotchPhase?
    private var timeline: QualifyingTimeline?

    /// Poll cadence — sequential endpoint fetches stay under OpenF1 rate limits.
    private static let pollInterval: TimeInterval = 2

    init(
        sessionKey: Int,
        circuitName: String,
        profile: SessionProfile = .grandPrixQualifying,
        sessionEnd: Date? = nil,
        clock: Clock = .realtime,
        requiresAuth: Bool = true,
        client: OpenF1Client = .shared
    ) {
        self.clock = clock
        self.buffer = LiveSessionBuffer(
            sessionKey: sessionKey,
            circuitName: circuitName,
            profile: profile
        )
        self.sessionEnd = sessionEnd
        self.requiresAuth = requiresAuth
        self.client = client
    }

    /// Historical validation — Zandvoort 2025 qualifying, no auth required.
    static func historical(
        sessionKey: Int = 9916,
        circuitName: String = "Circuit Zandvoort",
        profile: SessionProfile = .grandPrixQualifying
    ) -> LiveFeed {
        LiveFeed(
            sessionKey: sessionKey,
            circuitName: circuitName,
            profile: profile,
            clock: .rehearsal,
            requiresAuth: false
        )
    }

    /// Resolve the current weekend's qualifying session from the bundled schedule.
    static func resolve(
        season: Int,
        race: RaceInfo,
        client: OpenF1Client = .shared
    ) async throws -> LiveFeed {
        let (session, circuit) = try await client.resolveQualifyingSession(
            season: season,
            race: race
        )
        return LiveFeed(
            sessionKey: session.session_key,
            circuitName: circuit,
            // Read from the session OpenF1 actually resolved, never from the
            // local calendar: it carries the type (practice/qualifying/race),
            // the sprint-vs-Grand-Prix format behind the 12/10/8 vs 18/15/12
            // segment lengths, and the scheduled length a practice clock needs.
            profile: SessionProfile(session: session),
            sessionEnd: session.date_end
        )
    }

    /// The instant the timeline is queried for. Wall time on a real session;
    /// shifted into the recording on a rehearsal.
    private var sessionNow: Date { Date().addingTimeInterval(timeShift) }

    /// Past the scheduled end by enough margin to cover a red-flagged session
    /// running long. Only meaningful for a real session.
    private var hasRetired: Bool {
        guard clock == .realtime, let sessionEnd else { return false }
        return Date() > sessionEnd.addingTimeInterval(Self.retirementGrace)
    }

    private static let retirementGrace: TimeInterval = 15 * 60

    // MARK: SessionFeed

    func start() {
        guard pollTask == nil else { return }

        pollTask = Task { [weak self] in
            await self?.pollLoop()
        }

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer

        tick()
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        tickTimer?.invalidate()
        tickTimer = nil
        timeline = nil
        emit(.dormant)
        onDetached?()
    }

    // MARK: Polling

    private func pollLoop() async {
        do {
            try await pollOnce(initial: true)
        } catch {
            log.error("Live initial poll failed: \(error.localizedDescription)")
        }

        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.pollInterval))
            guard !Task.isCancelled else { break }

            if hasRetired {
                log.info("Live feed retired — session ended")
                stop()
                break
            }

            do {
                try await pollOnce(initial: false)
            } catch OpenF1ClientError.unauthorized where requiresAuth {
                log.notice("Live feed stopped — OpenF1 sign-in required")
                stop()
                break
            } catch {
                log.error("Live poll failed: \(error.localizedDescription)")
            }
        }
    }

    private func pollOnce(initial: Bool) async throws {
        let key = buffer.sessionKey

        if initial || buffer.drivers.isEmpty {
            let drivers = try await client.fetchDrivers(sessionKey: key)
            buffer.replaceDrivers(drivers)
        }

        let rcSince = initial ? nil : buffer.raceControlSince
        let posSince = initial ? nil : buffer.positionSince
        let lapSince = initial ? nil : buffer.lapsSince

        // Sequential fetches — ~3 req / 2 s, under the 3 req/s cap.
        buffer.mergeRaceControl(try await client.fetchRaceControl(sessionKey: key, since: rcSince))
        buffer.mergePosition(try await client.fetchPosition(sessionKey: key, since: posSince))
        buffer.mergeLaps(try await client.fetchLaps(sessionKey: key, since: lapSince))

        if clock == .rehearsal, timeShift == 0 {
            pinRehearsalClock()
        }

        timeline = buffer.timeline(now: sessionNow)
        tick()
    }

    /// Line the recording's first green light up with the moment the feed
    /// started, so a completed session plays through the live derivation at
    /// real speed.
    private func pinRehearsalClock() {
        let statuses = buffer.raceControl.filter { $0.category == "SessionStatus" }
        guard let opening = statuses
            .filter({ $0.message.uppercased().contains("STARTED") })
            .map(\.date)
            .min()
        else { return }

        timeShift = opening.timeIntervalSince(Date())
        log.info("Rehearsal clock pinned to \(opening) (shift \(Int(self.timeShift))s)")
    }

    // MARK: Tick

    private func tick() {
        let now = sessionNow
        let active = timeline ?? buffer.timeline(now: now)

        if let state = active.state(at: now) {
            emit(.live(state))
        } else {
            emit(.dormant)
        }
    }

    private func emit(_ phase: NotchPhase) {
        guard phase != lastPhase else { return }
        lastPhase = phase
        onChange?(phase)
    }
}
