//
//  SessionResult.swift
//
//  A finished session's classification, from OpenF1 `/v1/session_result`.
//
//  This is the "what happened" half of the notch. The live timeline can only
//  describe a session while it is running; the moment the chequered flag falls
//  it has nothing to say, and the notch used to drop straight back to a
//  countdown for a race three days away — past the FP1 that had just finished
//  and the qualifying session before it.
//
//  Historical results are free on OpenF1; no subscription and no sign-in.
//
//  Source: https://openf1.org — CC BY-NC-SA 4.0.
//

import Foundation
import SwiftUI

// MARK: - Wire type

/// One classified car. The value *shapes* here vary by session type, which is
/// the whole difficulty:
///
/// - practice / race: `duration` is a single number, `gap_to_leader` a number
///   or a string like `+1 LAP`.
/// - qualifying: both are arrays indexed by segment, with `null` for the
///   segments a driver never reached.
///
/// So both are decoded leniently into one shape rather than modelled twice.
struct OpenF1SessionResult: Decodable {
    let position: Int?
    let driver_number: Int
    let number_of_laps: Int?
    let points: Double?
    let dnf: Bool
    let dns: Bool
    let dsq: Bool

    /// Per-segment times, most significant last. A single-element array for
    /// practice and race.
    let durations: [Double?]

    /// Gap to the leader, in whatever form the API gave it.
    let gap: Gap

    enum Gap: Equatable {
        /// A time gap in seconds. Zero means "is the leader".
        case seconds(Double)
        /// A lap gap the API expresses as text, e.g. `+1 LAP`.
        case text(String)
        case none
    }

    private enum CodingKeys: String, CodingKey {
        case position, driver_number, number_of_laps, points, dnf, dns, dsq
        case duration, gap_to_leader
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        position = try c.decodeIfPresent(Int.self, forKey: .position)
        driver_number = try c.decode(Int.self, forKey: .driver_number)
        number_of_laps = try c.decodeIfPresent(Int.self, forKey: .number_of_laps)
        points = try c.decodeIfPresent(Double.self, forKey: .points)
        dnf = (try? c.decode(Bool.self, forKey: .dnf)) ?? false
        dns = (try? c.decode(Bool.self, forKey: .dns)) ?? false
        dsq = (try? c.decode(Bool.self, forKey: .dsq)) ?? false

        if let list = try? c.decode([Double?].self, forKey: .duration) {
            durations = list
        } else if let single = try? c.decode(Double.self, forKey: .duration) {
            durations = [single]
        } else {
            durations = []
        }

        if let list = try? c.decode([Double?].self, forKey: .gap_to_leader) {
            gap = list.compactMap { $0 }.last.map(Gap.seconds) ?? .none
        } else if let single = try? c.decode(Double.self, forKey: .gap_to_leader) {
            gap = .seconds(single)
        } else if let text = try? c.decode(String.self, forKey: .gap_to_leader) {
            gap = .text(text)
        } else {
            gap = .none
        }
    }

    /// The time that classified this driver: the last segment they set a lap
    /// in, or their race time.
    var classifyingTime: Double? { durations.compactMap { $0 }.last }

    /// How far through the segments they got. 1-based; nil outside qualifying.
    var reachedSegment: Int? {
        guard durations.count > 1 else { return nil }
        guard let index = durations.lastIndex(where: { $0 != nil }) else { return nil }
        return index + 1
    }
}

// MARK: - State

/// What is on track next, so a finished session does not read as the end of
/// the weekend. Nil once the last session of the meeting has run.
struct NextSession: Equatable {
    /// Compact name — `SPRINT`, `QUALI`, `FP2`.
    let label: String
    let start: Date
}

/// One driver's lap-time trace, for the comparison chart.
struct LapTrace: Identifiable, Equatable {
    let driverNumber: Int
    let code: String
    let color: Color

    /// The lap this trace is of, formatted.
    let lapTime: String

    /// Sector times for that lap, S1..S3. Drives the sector bar.
    let sectors: [TimeInterval?]

    /// Fraction of the lap at which sectors 1 and 2 end. Empty when the
    /// sector times were missing.
    let sectorFractions: [Double]

    /// Speed in km/h, sampled at even fractions of the lap.
    ///
    /// This is the shape of the lap: straights high, braking zones as sharp
    /// dips. Two laps overlaid is the standard telemetry comparison — you can
    /// see who braked later and who carried more speed through a corner,
    /// which is the question a classification cannot answer.
    let speed: [Double]

    var id: Int { driverNumber }
}

/// A finished session, ready to render.
struct SessionResultState: Equatable {
    let segment: SessionSegment
    let circuitName: String

    /// Header and pill label. Held rather than derived from `segment`, which
    /// only ever describes one qualifying phase.
    let title: String

    /// When the session ended. Drives the "2h ago" stamp.
    let finishedAt: Date

    /// Classified order, position 1 first. Unclassified cars sort last.
    let entries: [SessionEntry]

    /// The next session of this weekend. A `var` because the classification is
    /// cached per session — it never changes — while what comes next does.
    var next: NextSession?

    /// The three that matter for the collapsed pill.
    var podium: [SessionEntry] { Array(entries.prefix(3)) }

    /// Speed traces for the top two, for the telemetry comparison. Empty when
    /// the fetch failed or the session has no usable laps — the chart says so.
    var traces: [LapTrace] = []

    /// Fastest sector time anyone set, S1 / S2 / S3. Drives the purple chips,
    /// exactly as `SessionState.bestSectors` does for a running session.
    var bestSectors: [TimeInterval?] {
        (0..<3).map { index in
            entries.compactMap { entry in
                entry.sectors.indices.contains(index) ? entry.sectors[index] : nil
            }.min()
        }
    }

    /// Personal-best sector per driver, across the whole session.
    ///
    /// The same rule the live timeline uses: minimum per sector across every
    /// lap, tracked independently of the best lap, and pit-out laps excluded.
    /// Keeping the two derivations identical is what stops a session's
    /// sectors changing the moment the chequered flag falls.
    private static func bestSectors(from laps: [OpenF1Lap]) -> [Int: [TimeInterval?]] {
        var best: [Int: [TimeInterval?]] = [:]
        for lap in laps where lap.is_pit_out_lap != true {
            var driver = best[lap.driver_number] ?? [nil, nil, nil]
            for (index, sector) in lap.sectors.enumerated() {
                guard let sector, sector > 0 else { continue }
                if let existing = driver[index], existing <= sector { continue }
                driver[index] = sector
            }
            best[lap.driver_number] = driver
        }
        return best
    }

    /// Direct construction, for previews and for anything that has already
    /// resolved its entries.
    init(
        segment: SessionSegment,
        circuitName: String,
        title: String,
        finishedAt: Date,
        entries: [SessionEntry],
        next: NextSession? = nil
    ) {
        self.segment = segment
        self.circuitName = circuitName
        self.title = title
        self.finishedAt = finishedAt
        self.entries = entries
        self.next = next
    }

    /// Build from the raw endpoints.
    ///
    /// - Parameter cut: how many cars advanced from the first segment, used
    ///   only to label a qualifying result — nil for practice and races.
    /// - Parameter laps: every lap of the session, for the SEC columns.
    ///   `session_result` carries only a classifying time, but `/v1/laps`
    ///   keeps its sector splits after the flag — a finished session's
    ///   sectors are as available as a running one's, they just live on a
    ///   different endpoint. Pass an empty array to render them as dashes.
    init(
        segment: SessionSegment,
        circuitName: String,
        title: String,
        finishedAt: Date,
        results: [OpenF1SessionResult],
        drivers: [OpenF1Driver],
        laps: [OpenF1Lap] = [],
        next: NextSession? = nil
    ) {
        self.segment = segment
        self.circuitName = circuitName
        self.title = title
        self.finishedAt = finishedAt
        self.next = next

        let byNumber = Dictionary(
            drivers.map { ($0.driver_number, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let isRace = segment.isRace
        let sectors = Self.bestSectors(from: laps)

        let sortedResults = results
            .sorted { a, b in
                // Unclassified cars have no position and belong at the bottom.
                switch (a.position, b.position) {
                case let (l?, r?): return l < r
                case (nil, _?):    return false
                case (_?, nil):    return true
                default:           return a.driver_number < b.driver_number
                }
            }
            .enumerated()
            .map { index, result in
                let driver = byNumber[result.driver_number]

                let override: String?
                if result.dsq        { override = "DSQ" }
                else if result.dns   { override = "DNS" }
                else if result.dnf   { override = "DNF" }
                else if case .text(let text) = result.gap { override = text.uppercased() }
                else { override = nil }

                let gapSeconds: Double?
                if case .seconds(let value) = result.gap { gapSeconds = value } else { gapSeconds = nil }

                return SessionEntry(
                    position: result.position ?? (index + 1),
                    driverNumber: result.driver_number,
                    code: driver?.name_acronym ?? "—",
                    last: driver?.last_name ?? "Car \(result.driver_number)",
                    teamColor: Color(hex: driver?.team_colour.map { "#\($0)" } ?? "#71717a"),
                    team: driver?.team_name?.shortTeamName ?? "",
                    bestLap: result.classifyingTime,
                    gap: gapSeconds,
                    sectors: sectors[result.driver_number] ?? [nil, nil, nil],
                    gapOverride: override,
                    isTotalTime: isRace,
                    leaderLabel: segment.leaderLabel
                )
            }
        entries = sortedResults
    }
}
