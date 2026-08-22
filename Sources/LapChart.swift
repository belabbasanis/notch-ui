//
//  LapChart.swift
//
//  The two-car speed-trace comparison, after the Motorsport.com telemetry
//  overlay: a sector bar across the top, two laps drawn as speed against
//  distance, and the corners where the two drivers differed most.
//
//  Shown once a session has ended. While one is running the grid is the more
//  useful surface — nobody watching Q1 wants a telemetry trace, they want the
//  order. Afterwards the order is settled and how it was set is what is left.
//
//  Two cars, not five. Every car takes the same corners, so five speed traces
//  overlay almost exactly: the differences are tens of km/h inside a 220 km/h
//  range, and the lines become a tangle. Two separate cleanly and are the
//  comparison anyone actually makes.
//

import SwiftUI

struct LapChart: View {

    let traces: [LapTrace]

    /// Speed range across both laps, padded so the trace does not touch the
    /// edges of the plot.
    private var bounds: (low: Double, high: Double)? {
        let all = traces.flatMap(\.speed)
        guard let low = all.min(), let high = all.max(), high > low else { return nil }
        let padding = (high - low) * 0.08
        return (low - padding, high + padding)
    }

    var body: some View {
        GeometryReader { proxy in
            if let bounds {
                ZStack {
                    gridRules(in: proxy.size, bounds: bounds)

                    ForEach(traces) { trace in
                        path(for: trace, in: proxy.size, bounds: bounds)
                            .stroke(
                                trace.color,
                                style: StrokeStyle(
                                    lineWidth: TerminalLayout.traceWidth,
                                    lineCap: .round,
                                    lineJoin: .round
                                )
                            )
                    }

                    gridLabels(in: proxy.size, bounds: bounds)
                    apexLabels(in: proxy.size, bounds: bounds)
                }
            } else {
                empty
            }
        }
        .frame(height: TerminalLayout.plotHeight)
    }

    // MARK: Speed axis

    @ViewBuilder
    private func gridRules(in size: CGSize, bounds: (low: Double, high: Double)) -> some View {
        ForEach(Self.ticks(from: bounds.low, to: bounds.high), id: \.self) { value in
            Rectangle()
                .fill(F1Theme.Terminal.rule)
                .frame(height: TerminalLayout.ruleHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .offset(y: Self.y(for: value, in: size, bounds: bounds))
        }
    }

    /// Tick labels, over the traces on a plate of the screen colour so a line
    /// passing underneath cannot break them up.
    @ViewBuilder
    private func gridLabels(in size: CGSize, bounds: (low: Double, high: Double)) -> some View {
        ForEach(Self.ticks(from: bounds.low, to: bounds.high), id: \.self) { value in
            Text("\(Int(value))")
                .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .regular))
                .foregroundStyle(F1Theme.Terminal.muted.opacity(0.75))
                .padding(.horizontal, 2)
                .background(F1Theme.Terminal.screen.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .offset(y: Self.y(for: value, in: size, bounds: bounds)
                    - TerminalLayout.footerSize - 2)
        }
    }

    /// Faster is higher, matching the table where P1 is the top row.
    private static func y(
        for value: Double,
        in size: CGSize,
        bounds: (low: Double, high: Double)
    ) -> CGFloat {
        let range = bounds.high - bounds.low
        guard range > 0 else { return 0 }
        return size.height * CGFloat(1 - (value - bounds.low) / range)
    }

    /// Round speeds spanning the range, in km/h.
    private static func ticks(from low: Double, to high: Double) -> [Double] {
        let span = high - low
        guard span > 0 else { return [] }
        let step = [25.0, 50, 100].first { span / $0 <= 4 } ?? 100
        var value = (low / step).rounded(.up) * step
        var out: [Double] = []
        while value <= high, out.count < 6 {
            out.append(value)
            value += step
        }
        return out
    }

    // MARK: Corners

    /// The three corners where the two drivers differed most.
    ///
    /// Every corner is visible as a dip in the trace already; labelling all
    /// twelve would cover the data it is describing. Three names the places
    /// the lap was actually won and lost.
    @ViewBuilder
    private func apexLabels(in size: CGSize, bounds: (low: Double, high: Double)) -> some View {
        ForEach(apexDeltas(), id: \.index) { apex in
            let stepX = size.width / CGFloat(max(traces[0].speed.count - 1, 1))
            Text("\(apex.code) +\(Int(apex.delta.rounded()))")
                .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .bold))
                .foregroundStyle(apex.color)
                .fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .offset(
                    x: min(max(CGFloat(apex.index) * stepX - 14, 0), size.width - 34),
                    y: Self.y(for: apex.speed, in: size, bounds: bounds) + 3
                )
        }
    }

    private struct ApexDelta {
        let index: Int
        let code: String
        let color: Color
        let delta: Double
        /// Minimum speed of the slower car, so the label sits under the dip.
        let speed: Double
    }

    private func apexDeltas() -> [ApexDelta] {
        guard traces.count == 2 else { return [] }
        let a = traces[0]
        let b = traces[1]

        return Telemetry.apexes(in: a.speed)
            .compactMap { index -> ApexDelta? in
                guard a.speed.indices.contains(index), b.speed.indices.contains(index) else {
                    return nil
                }
                let difference = a.speed[index] - b.speed[index]
                guard abs(difference) >= 2 else { return nil }
                let faster = difference > 0 ? a : b
                return ApexDelta(
                    index: index,
                    code: faster.code,
                    color: faster.color,
                    delta: abs(difference),
                    speed: min(a.speed[index], b.speed[index])
                )
            }
            .sorted { $0.delta > $1.delta }
            .prefix(3)
            .sorted { $0.index < $1.index }
    }

    // MARK: Trace

    /// One lap, as a smooth curve through every sample.
    ///
    /// Catmull-Rom, converted to cubic Bezier: the curve passes through each
    /// sample exactly, so a braking zone stays sharp rather than being
    /// averaged into a gentle bend. A plain polyline read as jagged at this
    /// size, and a smoothing filter would have rounded off the very features
    /// the chart exists to show.
    private func path(
        for trace: LapTrace,
        in size: CGSize,
        bounds: (low: Double, high: Double)
    ) -> Path {
        let count = trace.speed.count
        let stepX = count > 1 ? size.width / CGFloat(count - 1) : size.width

        let points: [CGPoint] = trace.speed.enumerated().map { index, value in
            CGPoint(x: CGFloat(index) * stepX, y: Self.y(for: value, in: size, bounds: bounds))
        }

        return Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            guard points.count > 2 else {
                points.dropFirst().forEach { path.addLine(to: $0) }
                return
            }

            for index in 0..<(points.count - 1) {
                let p0 = points[max(index - 1, 0)]
                let p1 = points[index]
                let p2 = points[index + 1]
                let p3 = points[min(index + 2, points.count - 1)]

                let control1 = CGPoint(
                    x: p1.x + (p2.x - p0.x) / 6,
                    y: p1.y + (p2.y - p0.y) / 6
                )
                let control2 = CGPoint(
                    x: p2.x - (p3.x - p1.x) / 6,
                    y: p2.y - (p3.y - p1.y) / 6
                )
                path.addCurve(to: p2, control1: control1, control2: control2)
            }
        }
    }

    /// A session with no usable telemetry — a cancelled practice, or a fetch
    /// that failed. Says so rather than drawing an empty box.
    private var empty: some View {
        Text("NO TELEMETRY")
            .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .medium))
            .foregroundStyle(F1Theme.Terminal.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Sector bar

/// Three segments across the width, each driver's sector time above, the
/// faster one in that driver's colour.
///
/// Sits in the column-header row's slot, so the chart and the table put their
/// headings on exactly the same line.
///
/// This is the part of the reference chart that does the most work per pixel:
/// it says who won each third of the lap, which the trace shape alone cannot.
struct SectorBar: View {

    let traces: [LapTrace]

    /// Sector colours, from the Motorsport.com original.
    private static let tints: [Color] = [
        Color(hex: "#ff2d55"), Color(hex: "#32ade6"), Color(hex: "#ffcc00"),
    ]

    /// Where sectors 1 and 2 end, as fractions of the lap. Falls back to
    /// thirds only when the sector times were missing.
    private var bounds: [Double] {
        let fractions = traces.first?.sectorFractions ?? []
        return fractions.count == 2 ? fractions : [1.0 / 3, 2.0 / 3]
    }

    var body: some View {
        GeometryReader { proxy in
            let widths = [
                bounds[0],
                bounds[1] - bounds[0],
                1 - bounds[1],
            ].map { CGFloat($0) * proxy.size.width }

            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { sector in
                    VStack(alignment: .leading, spacing: 1) {
                        times(for: sector)
                        Rectangle()
                            .fill(Self.tints[sector])
                            .frame(height: 2)
                    }
                    .frame(width: max(widths[sector] - 2, 0), alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func times(for sector: Int) -> some View {
        let values = traces.map { $0.sectors.indices.contains(sector) ? $0.sectors[sector] : nil }
        let best = values.compactMap { $0 }.min()

        HStack(spacing: 5) {
            ForEach(Array(traces.enumerated()), id: \.element.id) { index, trace in
                if let value = values[index] {
                    Text(String(format: "%.3f", value))
                        .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .bold))
                        // The quicker driver's time in their own colour; the
                        // slower one recedes. Same idea as the purple sector
                        // in the table.
                        .foregroundStyle(
                            value == best ? trace.color : F1Theme.Terminal.muted
                        )
                }
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

// MARK: - Legend

/// The chart's footer.
///
/// Takes the slot the table uses for `RACE DETAILS`, which the chart has no
/// use for — the header above it already carries the countdown. Naming the
/// chart and identifying the two laps is a better use of the line, and it
/// leaves the top slot free for the sector bar.
struct LapChartLegend: View {

    let traces: [LapTrace]

    var body: some View {
        HStack(spacing: 0) {
            Text("SPEED TRACE")
                .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .bold))
                .foregroundStyle(F1Theme.Terminal.headerLabel)
                .padding(.trailing, TerminalLayout.columnGap)

            HStack(spacing: TerminalLayout.columnGap) {
                ForEach(traces) { trace in
                    HStack(spacing: 4) {
                        Capsule()
                            .fill(trace.color)
                            .frame(width: 2, height: TerminalLayout.footerSize * 0.85)

                        Text(trace.code)
                            .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .bold))
                            .foregroundStyle(F1Theme.Terminal.text)

                        Text(trace.lapTime)
                            .font(F1Theme.Terminal.mono(TerminalLayout.footerSize, .medium))
                            .foregroundStyle(F1Theme.Terminal.muted)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .frame(height: TerminalLayout.footerHeight, alignment: .leading)
    }
}
