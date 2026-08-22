//
//  Telemetry.swift
//
//  Turns OpenF1 `car_data` into the time-delta traces the lap chart plots.
//
//  The delta is the question a classification cannot answer. A table says NOR
//  beat RUS by 0.102s; a delta says WHERE — that RUS was ahead through the
//  banking and lost all of it under braking for Tarzan. It is the standard
//  telemetry comparison, and the only thing on this panel that explains a gap
//  rather than reporting one.
//
//  There is no distance channel in the feed, so distance is integrated from
//  speed. Checked against the 2026 Zandvoort pole lap: 267 samples integrate
//  to 4200 m against a real lap of 4259 m, 1.4% low. That error is systematic
//  — every driver is measured the same way — so it very largely cancels in a
//  delta between two of them.
//

import Foundation

enum Telemetry {

    /// One point on a driver's lap: how long they had been going, and how far
    /// they had got.
    struct Sample {
        let elapsed: TimeInterval
        let distance: Double
        /// km/h at this point.
        let speed: Double
    }

    /// How many points each trace is resampled to. 160 across ~4.2 km is a
    /// point every 26 m — finer than the panel can draw at 482pt wide, and
    /// cheap enough to rebuild on every poll.
    static let resolution = 160

    // MARK: Building

    /// Integrate speed into distance, and normalise time onto the lap's known
    /// duration.
    ///
    /// The normalisation is the load-bearing part. `car_data` is ~3.8 Hz, so
    /// the first sample lands up to 0.26s after the lap actually started and
    /// the last up to 0.26s before it ended — and those offsets differ per
    /// driver. Left raw, that sampling jitter is the same size as the gaps
    /// being measured: it put ANT 0.339s behind NOR where the sheet says
    /// 0.133s.
    ///
    /// `lapDuration` is known exactly from the timing feed, so the elapsed
    /// axis is stretched onto it. Telemetry then supplies only the SHAPE of
    /// the lap, which is what it is good for, and the endpoints agree with the
    /// classification because they are the classification. The stretch is
    /// about 0.4%.
    static func curve(
        from data: [OpenF1CarData],
        lapStart: Date,
        lapDuration: TimeInterval
    ) -> [Sample] {
        var raw: [(elapsed: TimeInterval, distance: Double, speed: Double)] = []
        var distance: Double = 0
        var previous: Date?

        for point in data.sorted(by: { $0.date < $1.date }) {
            guard let speed = point.speed else { continue }
            if let previous {
                // km/h to m/s, times the gap since the last sample.
                distance += Double(speed) / 3.6 * point.date.timeIntervalSince(previous)
            }
            previous = point.date
            raw.append((point.date.timeIntervalSince(lapStart), distance, Double(speed)))
        }

        guard let first = raw.first, let last = raw.last,
              last.elapsed > first.elapsed
        else { return [] }

        let covered = last.elapsed - first.elapsed
        return raw.map { sample in
            Sample(
                elapsed: (sample.elapsed - first.elapsed) / covered * lapDuration,
                distance: sample.distance,
                speed: sample.speed
            )
        }
    }

    /// Elapsed time at a given distance, linearly interpolated between
    /// samples. Clamped at both ends rather than extrapolated.
    static func elapsed(at distance: Double, in curve: [Sample]) -> TimeInterval? {
        guard let first = curve.first, let last = curve.last else { return nil }
        if distance <= first.distance { return first.elapsed }
        if distance >= last.distance { return last.elapsed }

        for index in 1..<curve.count {
            let a = curve[index - 1]
            let b = curve[index]
            guard distance <= b.distance else { continue }
            let span = b.distance - a.distance
            let progress = span > 0 ? (distance - a.distance) / span : 0
            return a.elapsed + (b.elapsed - a.elapsed) * progress
        }
        return last.elapsed
    }

    /// Speed resampled onto even fractions of the lap.
    ///
    /// Fractions, not metres: integrating speed gives each driver a slightly
    /// different total — 4199 m against 4222 m on the same 4259 m lap — so
    /// absolute distance would line the two cars up at different points on the
    /// track. Every driver covers the same lap, so proportion of it is the
    /// honest common axis.
    static func speedTrace(_ curve: [Sample]) -> [Double] {
        guard curve.count > 1, let total = curve.last?.distance, total > 0 else { return [] }
        return (0..<resolution).map { step in
            let fraction = Double(step) / Double(resolution - 1)
            return speed(at: fraction * total, in: curve)
        }
    }

    /// Speed at a distance, linearly interpolated. Clamped at both ends.
    static func speed(at distance: Double, in curve: [Sample]) -> Double {
        guard let first = curve.first, let last = curve.last else { return 0 }
        if distance <= first.distance { return first.speed }
        if distance >= last.distance { return last.speed }

        for index in 1..<curve.count {
            let a = curve[index - 1]
            let b = curve[index]
            guard distance <= b.distance else { continue }
            let span = b.distance - a.distance
            let progress = span > 0 ? (distance - a.distance) / span : 0
            return a.speed + (b.speed - a.speed) * progress
        }
        return last.speed
    }

    /// Fraction of the lap at which each sector ends.
    ///
    /// The sector bar's whole job is to say which stretch of the trace belongs
    /// to which sector, and the X axis is DISTANCE. Sectors are given as
    /// times, and a sector full of slow corners covers less ground per second,
    /// so thirds of the lap by time are not thirds by distance. On the
    /// Zandvoort pole lap the real boundaries are at 35.1% and 69.3%, where
    /// equal thirds would put them at 33.3% and 66.7% — 9pt and 13pt out on a
    /// 482pt bar.
    ///
    /// Each sector time is looked up on the elapsed axis and converted back to
    /// distance, which the curve already carries for both.
    static func sectorFractions(_ curve: [Sample], sectors: [TimeInterval?]) -> [Double] {
        guard let total = curve.last?.distance, total > 0,
              sectors.count >= 2,
              let first = sectors[0], let second = sectors[1]
        else { return [] }

        return [first, first + second].map { elapsed in
            min(max(distance(atElapsed: elapsed, in: curve) / total, 0), 1)
        }
    }

    /// Distance covered by a given point in the lap. The inverse of `elapsed`.
    static func distance(atElapsed elapsed: TimeInterval, in curve: [Sample]) -> Double {
        guard let first = curve.first, let last = curve.last else { return 0 }
        if elapsed <= first.elapsed { return first.distance }
        if elapsed >= last.elapsed { return last.distance }

        for index in 1..<curve.count {
            let a = curve[index - 1]
            let b = curve[index]
            guard elapsed <= b.elapsed else { continue }
            let span = b.elapsed - a.elapsed
            let progress = span > 0 ? (elapsed - a.elapsed) / span : 0
            return a.distance + (b.distance - a.distance) * progress
        }
        return last.distance
    }

    // MARK: Corners

    /// Indices of the corners, found as prominent minima in the speed trace.
    ///
    /// There is no corner data in the feed — `/corners`, `/circuits` and
    /// `/track` are all 404 — so a corner is defined here as what it physically
    /// is: a place the car slowed down a lot and sped up again.
    ///
    /// `prominence` is in km/h and is what separates a corner from sampling
    /// noise or a lift. 25 finds the braking zones and ignores flat-out kinks,
    /// which is the right trade for a chart that only labels a handful.
    static func apexes(in trace: [Double], prominence: Double = 25) -> [Int] {
        guard trace.count > 4 else { return [] }
        var found: [Int] = []

        for index in 1..<(trace.count - 1) {
            let value = trace[index]
            guard value <= trace[index - 1], value < trace[index + 1] else { continue }

            // Climb out both ways; a real corner is a dip between two peaks.
            var left = index
            while left > 0, trace[left - 1] >= trace[left] { left -= 1 }
            var right = index
            while right < trace.count - 1, trace[right + 1] >= trace[right] { right += 1 }

            let rise = min(trace[left], trace[right]) - value
            guard rise >= prominence else { continue }

            // Collapse plateaus and near-duplicates into one corner.
            if let last = found.last, index - last < 3 {
                if trace[index] < trace[last] { found[found.count - 1] = index }
                continue
            }
            found.append(index)
        }
        return found
    }
}
