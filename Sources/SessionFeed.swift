//
//  SessionFeed.swift
//
//  The seam between "what is happening on track" and "what the notch shows".
//
//  Two implementations are intended: `ReplayFeed`, which plays a recorded
//  session back against the wall clock, and a future `LiveFeed` polling
//  OpenF1's live endpoints. The views never learn which one is attached.
//
//  Replay is not scaffolding. The next qualifying session is weeks away, and a
//  live UI you can observe for one hour, once, is a UI you cannot build. Replay
//  gives a deterministic, repeatable feed and lets you sit inside the last
//  ninety seconds of Q1 — the only part of the session where the layout is
//  under real pressure — for as long as it takes to get it right.
//

import Foundation
import SwiftUI
import os

private let log = Logger(subsystem: "island-f1", category: "feed")

// MARK: - Protocol

@MainActor
protocol SessionFeed: AnyObject {
    /// Called whenever the phase changes. Always delivered on the main actor.
    var onChange: ((NotchPhase) -> Void)? { get set }

    func start()
    func stop()
}

// MARK: - Replay

@MainActor
final class ReplayFeed: SessionFeed {

    var onChange: ((NotchPhase) -> Void)?

    private let timeline: QualifyingTimeline
    private let speed: Double

    /// Where in the recorded session playback begins. Mutable so a running
    /// feed can be re-seeked without reloading and re-indexing the fixture.
    private var sessionStart: Date

    /// Wall-clock instant at which playback began.
    private var startedAt: Date?
    private var timer: Timer?
    private var lastPhase: NotchPhase?

    /// - Parameters:
    ///   - url: fixture written by `scripts/fetch-quali-fixture.mjs`.
    ///   - speed: playback multiplier. 1 is real time.
    ///   - beginAt: where in the session to start. Defaults to the opening of
    ///     Q1; pass a later instant to jump straight to the interesting part.
    init(url: URL, speed: Double = 1, beginAt: Date? = nil) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithFractionalSeconds

        let fixture = try decoder.decode(QualifyingFixture.self, from: Data(contentsOf: url))
        timeline = QualifyingTimeline(fixture: fixture)
        self.speed = speed
        sessionStart = beginAt ?? timeline.start

        log.info(
            """
            Replay loaded: \(fixture.session.circuit) \(fixture.session.year), \
            \(self.timeline.phases.count) phases, cuts \
            \(self.timeline.format.advancingFromQ1)/\(self.timeline.format.advancingFromQ2), \
            speed \(speed)x
            """
        )
    }

    /// Convenience: the bundled fixture, if one was copied into the app.
    static func bundled(speed: Double = 1, beginAt: Date? = nil) -> ReplayFeed? {
        guard let url = Bundle.main.url(forResource: "quali-fixture", withExtension: "json") else {
            log.notice(
                """
                No quali-fixture.json in the bundle — the notch will stay \
                dormant. Generate one with scripts/fetch-quali-fixture.mjs in \
                the f1-atlas repo.
                """
            )
            return nil
        }

        do {
            return try ReplayFeed(url: url, speed: speed, beginAt: beginAt)
        } catch {
            log.error("Replay fixture failed to load: \(error.localizedDescription)")
            return nil
        }
    }

    /// Where the session's Q1 begins, so callers can offset from it.
    var sessionOpening: Date { timeline.start }

    /// Start of the given phase, for jumping into it.
    func opening(of phase: QualifyingPhase) -> Date? {
        timeline.phases.first { $0.phase == phase }?.start
    }

    /// Wall-clock length of a phase, taken from the recording. Phase durations
    /// differ between segments and may differ between seasons, so nothing here
    /// assumes 18/15/12.
    func duration(of phase: QualifyingPhase) -> TimeInterval {
        guard let window = timeline.phases.first(where: { $0.phase == phase }) else { return 0 }
        return window.end.timeIntervalSince(window.start)
    }

    /// The instant to start from for a given phase, optionally cued to the
    /// closing seconds of it.
    func beginning(of phase: QualifyingPhase, lastSeconds: TimeInterval? = nil) -> Date {
        guard let start = opening(of: phase) else { return timeline.start }
        guard let lastSeconds else { return start }
        return start.addingTimeInterval(max(0, duration(of: phase) - lastSeconds))
    }

    /// Move playback to an instant in the recording. Takes effect on the next
    /// tick; safe to call while running.
    func seek(to date: Date) {
        sessionStart = date
        startedAt = Date()
        lastPhase = nil
        if timer != nil { tick() }
    }

    // MARK: Control

    func start() {
        guard timer == nil else { return }
        startedAt = Date()

        // 1 Hz. The session clock is the fastest-changing thing on screen and
        // it is displayed to the second; order updates arrive about every four
        // seconds even on the live feed, so polling faster buys nothing.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        startedAt = nil
        emit(.dormant)
    }

    // MARK: Playback

    private func tick() {
        guard let startedAt else { return }

        let elapsed = Date().timeIntervalSince(startedAt) * speed
        let sessionTime = sessionStart.addingTimeInterval(elapsed)

        guard sessionTime <= timeline.end else {
            log.info("Replay reached the end of the session")
            stop()
            return
        }

        if let state = timeline.state(at: sessionTime) {
            emit(.live(state))
        } else {
            // Between phases — the notch drops back to dormant rather than
            // freezing on a stale Q1 order for the seven minutes before Q2.
            emit(.dormant)
        }
    }

    private func emit(_ phase: NotchPhase) {
        guard phase != lastPhase else { return }
        lastPhase = phase
        onChange?(phase)
    }
}

// MARK: - Director

/// Owns whichever feed is attached and pushes phases into the view models.
///
/// In production this is also where the bundled weekend schedule decides when
/// to arm a live feed at all: the app knows every session time offline, so it
/// only needs the network inside a session window rather than polling all week.
@MainActor
final class SessionDirector {

    private var feed: SessionFeed?
    private var apply: ((NotchPhase) -> Void)?

    /// Attach a feed and route its updates.
    func attach(_ feed: SessionFeed, apply: @escaping (NotchPhase) -> Void) {
        self.feed?.stop()
        self.feed = feed
        self.apply = apply

        feed.onChange = { phase in apply(phase) }
        feed.start()
    }

    func detach() {
        feed?.stop()
        feed = nil
    }

    /// Whether a qualifying session is scheduled to be running now, from the
    /// bundled schedule alone. No network.
    ///
    /// Sprint weekends carry two qualifying sessions under different keys, so
    /// both are considered.
    static func qualifyingWindow(in race: RaceInfo, at now: Date = .now) -> Bool {
        let keys = ["qualifying", "sprintQualifying"]
        let starts = keys.compactMap { race.weekend[$0] }

        return starts.contains { start in
            // Armed from 10 minutes before the green light to 75 minutes after,
            // which covers a red-flagged session running long.
            now >= start.addingTimeInterval(-600) && now <= start.addingTimeInterval(4_500)
        }
    }
}

// MARK: - Date decoding

extension JSONDecoder.DateDecodingStrategy {
    /// OpenF1 timestamps carry fractional seconds on some records and not on
    /// others (`13:18:00+00:00` alongside `13:18:00.042000+00:00`). The stock
    /// `.iso8601` strategy rejects the fractional form, so both are tried.
    static var iso8601WithFractionalSeconds: Self {
        .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)

            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: text) { return date }

            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: text) { return date }

            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Bad date: \(text)")
            )
        }
    }
}
