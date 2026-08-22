//
//  OpenF1Client.swift
//
//  REST client for OpenF1. Historical data is free; live window data uses the
//  bearer token from `OpenF1Auth`.
//
//  Source: https://openf1.org — CC BY-NC-SA 4.0.
//

import Foundation
import os

private let log = Logger(subsystem: "island-f1", category: "openf1-client")

enum OpenF1ClientError: LocalizedError {
    case unauthorized
    case notFound
    case network(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "OpenF1 authorization required — sign in from the menu."
        case .notFound:
            return "No matching OpenF1 session found."
        case .network(let detail):
            return detail
        }
    }
}

/// Thin wrapper around OpenF1 REST endpoints used by the qualifying feed.
@MainActor
final class OpenF1Client {

    static let shared = OpenF1Client()

    private let base = URL(string: "https://api.openf1.org/v1/")!
    private let auth = OpenF1Auth.shared
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601WithFractionalSeconds
        return d
    }()

    private init() {}

    // MARK: - Sessions

    /// Prefer OpenF1's current session (`session_key=latest`), then the bundled
    /// weekend schedule. Sign-in must not depend on a stale calendar window.
    func resolveQualifyingSession(
        season: Int,
        race: RaceInfo,
        now: Date = .now
    ) async throws -> (session: OpenF1Session, circuitLabel: String) {
        if let latest = try await fetchLatestSession() {
            log.info(
                "OpenF1 latest session \(latest.session_key) \(latest.session_name)"
            )
            // Both conditions, not either. `session_key=latest` returns
            // whatever session ran most recently — Practice 1 on a Friday
            // morning, the Grand Prix on a Sunday afternoon. Accepting a
            // non-qualifying session here fed a two-hour race into the
            // qualifying derivation: its race-control records carry no
            // `qualifying_phase` at all, so the whole thing collapsed into a
            // single fake "Q1" counting down from 18:00.
            if latest.isQualifying, latest.isLiveNow(at: now) {
                return (latest, latest.circuit_short_name ?? race.circuitName)
            }
        }

        let (sessionName, scheduledStart) = Self.qualifyingTarget(in: race, at: now)
        // Filtered, not trusted: `session_name` is a server-side match and a
        // qualifying-only feed must never be handed a practice or race key.
        let sessions = try await fetchSessions(
            year: season,
            countryName: race.country,
            sessionName: sessionName
        ).filter(\.isQualifying)

        guard !sessions.isEmpty else { throw OpenF1ClientError.notFound }

        let chosen: OpenF1Session
        if let scheduledStart {
            chosen = sessions.min(by: {
                abs($0.date_start.timeIntervalSince(scheduledStart))
                    < abs($1.date_start.timeIntervalSince(scheduledStart))
            }) ?? sessions[0]
        } else {
            chosen = sessions[0]
        }

        log.info(
            "Resolved OpenF1 session \(chosen.session_key) (\(chosen.session_name))"
        )
        return (chosen, chosen.circuit_short_name ?? race.circuitName)
    }

    func fetchLatestSession() async throws -> OpenF1Session? {
        let sessions: [OpenF1Session] = try await get(
            "sessions",
            params: [("session_key", "latest")]
        )
        return sessions.first
    }

    /// Which qualifying segment the schedule says is active, if any.
    static func qualifyingTarget(
        in race: RaceInfo,
        at now: Date = .now
    ) -> (sessionName: String, scheduledStart: Date?) {
        func inWindow(_ start: Date) -> Bool {
            now >= start.addingTimeInterval(-600) && now <= start.addingTimeInterval(4_500)
        }

        if race.sprintWeekend,
           let sq = race.weekend["sprintQualifying"],
           inWindow(sq) {
            return ("Sprint Qualifying", sq)
        }

        if let q = race.weekend["qualifying"], inWindow(q) {
            return ("Qualifying", q)
        }

        // Manual start outside the window — prefer main qualifying.
        return ("Qualifying", race.weekend["qualifying"] ?? race.weekend["sprintQualifying"])
    }

    func fetchSessions(
        year: Int,
        countryName: String,
        sessionName: String
    ) async throws -> [OpenF1Session] {
        try await get("sessions", params: [
            ("year", String(year)),
            ("country_name", countryName),
            ("session_name", sessionName),
        ])
    }

    /// Every session of one race weekend.
    ///
    /// `year` + `country_name` can span two meetings in a season (Imola and
    /// Monza are both Italy; the United States has three), so the meeting
    /// nearest the bundled race date wins.
    func fetchWeekend(season: Int, race: RaceInfo) async throws -> [OpenF1Session] {
        let all: [OpenF1Session] = try await get("sessions", params: [
            ("year", String(season)),
            ("country_name", race.country),
        ])
        guard !all.isEmpty else { throw OpenF1ClientError.notFound }

        let anchor = race.raceStartUtc ?? race.weekend["gp"] ?? all[0].date_start
        let meetings = Dictionary(grouping: all, by: \.meeting_key)

        let chosen = meetings.min { a, b in
            let da = a.value.map { abs($0.date_start.timeIntervalSince(anchor)) }.min() ?? .infinity
            let db = b.value.map { abs($0.date_start.timeIntervalSince(anchor)) }.min() ?? .infinity
            return da < db
        }

        return (chosen?.value ?? all).sorted { $0.date_start < $1.date_start }
    }

    /// Final classification for a completed session. Historical, so free.
    func fetchSessionResult(sessionKey: Int) async throws -> [OpenF1SessionResult] {
        try await get("session_result", params: [("session_key", String(sessionKey))])
    }

    // MARK: - Session data

    func fetchDrivers(sessionKey: Int) async throws -> [OpenF1Driver] {
        try await get("drivers", params: [("session_key", String(sessionKey))])
    }

    func fetchRaceControl(sessionKey: Int, since: Date?) async throws -> [OpenF1RaceControl] {
        try await get("race_control", params: sessionParams(sessionKey, dateField: "date", since: since))
    }

    func fetchPosition(sessionKey: Int, since: Date?) async throws -> [OpenF1Position] {
        try await get("position", params: sessionParams(sessionKey, dateField: "date", since: since))
    }

    func fetchLaps(sessionKey: Int, since: Date?) async throws -> [OpenF1Lap] {
        try await get("laps", params: sessionParams(sessionKey, dateField: "date_start", since: since))
    }

    /// Telemetry for one driver over one lap.
    ///
    /// Deliberately narrow: `car_data` is ~3.8 Hz, so a whole session for a
    /// whole field is hundreds of thousands of rows. Asking for one lap of one
    /// driver keeps it at ~270.
    func fetchCarData(
        sessionKey: Int,
        driverNumber: Int,
        from: Date,
        to: Date
    ) async throws -> [OpenF1CarData] {
        try await get("car_data", params: [
            ("session_key", String(sessionKey)),
            ("driver_number", String(driverNumber)),
            ("date>=", from.openF1Filter),
            ("date<=", to.openF1Filter),
        ])
    }

    private func sessionParams(
        _ sessionKey: Int,
        dateField: String,
        since: Date?
    ) -> [(String, String)] {
        var params = [("session_key", String(sessionKey))]
        // OpenF1 inequality filters are `date>=VALUE`, not `date>= = VALUE`.
        if let since {
            params.append(("\(dateField)>=", since.openF1Filter))
        }
        return params
    }

    // MARK: - HTTP

    private func get<T: Decodable>(_ path: String, params: [(String, String)]) async throws -> [T] {
        guard var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw OpenF1ClientError.network("Bad URL for \(path)")
        }
        components.percentEncodedQuery = encodedQuery(params)

        guard let url = components.url else {
            throw OpenF1ClientError.network("Bad URL for \(path)")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10

        if let token = try await auth.bearerToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenF1ClientError.network("No HTTP response")
        }

        switch http.statusCode {
        case 200:
            if let list = try? decoder.decode([T].self, from: data) {
                return list
            }
            // `session_key=latest` sometimes returns a single object.
            if let one = try? decoder.decode(T.self, from: data) {
                return [one]
            }
            return try decoder.decode([T].self, from: data)
        case 401, 403:
            auth.handleUnauthorized()
            throw OpenF1ClientError.unauthorized
        default:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw OpenF1ClientError.network("\(path) failed (\(http.statusCode)): \(body)")
        }
    }

    /// OpenF1 range filters (`date>=…`) must not go through `URLQueryItem`,
    /// which would emit `date>==…`.
    private func encodedQuery(_ params: [(String, String)]) -> String {
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?"))
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            if key.contains(">") || key.contains("<") {
                return "\(k)\(v)"
            }
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}

// MARK: - Date filter formatting

private extension Date {
    var openF1Filter: String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: self)
    }
}

extension OpenF1Session {
    /// Session is considered live from 30 min before start to 30 min after end
    /// (OpenF1's own live/historical cutoff).
    func isLiveNow(at now: Date = .now) -> Bool {
        let start = date_start.addingTimeInterval(-1_800)
        let end = (date_end ?? date_start.addingTimeInterval(7_200)).addingTimeInterval(1_800)
        return now >= start && now <= end
    }
}
