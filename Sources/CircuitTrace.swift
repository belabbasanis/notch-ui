//
//  CircuitTrace.swift
//
//  SwiftUI port of Grid Atlas' `components/site/circuit-trace.tsx`.
//
//  Same four layers, back to front:
//    1. track    — the unlit tube, so the shape reads before the light arrives
//    2. bloom    — a thick, blurred copy of the lit line: the glow
//    3. core     — the lit line itself
//    4. pursuit  — a single circulating dot
//
//  The web version expresses the draw as `stroke-dashoffset` over a path with
//  `pathLength={1}`, so every dash value is a fraction of one lap regardless of
//  whether the track is 3.3 km or 7 km. SwiftUI's `trim(from:to:)` is already
//  normalised that way, so the fractions carry over unchanged.
//
//  Timing is driven from a `TimelineView` clock rather than
//  `repeatForever` animations. That mirrors the reasoning in the web app's
//  globals.css: the lap draw and the dot are constant, predetermined motions,
//  so they should not compete with the interruptible spring driving the notch
//  open and closed.
//

import SwiftUI

struct CircuitTrace: View {

    let pathData: String

    /// Neon hue. Defaults to the F1 red used across Grid Atlas.
    var color: Color = F1Theme.neon

    /// Set false while the notch is closed. A `TimelineView(.animation)` ticks
    /// every frame, which is not something a permanently resident menu bar app
    /// should do while nothing is visible.
    var animating: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = Date()

    var body: some View {
        GeometryReader { geometry in
            // Stroke widths and blur radii below are quoted in source viewBox
            // units, matching the web component. One unit of the 100x100 box
            // is this many points once drawn.
            let unit = min(geometry.size.width, geometry.size.height) / 100

            if reduceMotion || !animating {
                // Show the finished lap rather than animating a light around
                // it, and drop the perpetual dot entirely. The information
                // survives; the motion doesn't.
                trace(unit: unit, draw: 1, pursuit: nil)
            } else {
                TimelineView(.animation) { context in
                    let elapsed = context.date.timeIntervalSince(started)
                    trace(
                        unit: unit,
                        draw: drawProgress(elapsed),
                        pursuit: pursuitPhase(elapsed)
                    )
                }
            }
        }
        .onAppear { started = Date() }
        // Restarting the clock on circuit change replays the lap from the
        // start line, matching the web app's keyed remount.
        .onChange(of: pathData) { _, _ in started = Date() }
    }

    // MARK: - Timing

    /// 1700ms, linear. Constant motion takes linear; anything eased reads as
    /// the car braking.
    private static let drawDuration: TimeInterval = 1.7

    /// One lap of the circulating dot.
    private static let lapDuration: TimeInterval = 9

    /// ~1.2% of a lap: reads as a car, not a comet.
    private static let dotLength: CGFloat = 0.012

    private func drawProgress(_ elapsed: TimeInterval) -> CGFloat {
        guard elapsed > 0 else { return 0 }
        return min(1, CGFloat(elapsed / Self.drawDuration))
    }

    /// Position of the dot as a fraction of a lap, or nil until the lap has
    /// finished drawing.
    private func pursuitPhase(_ elapsed: TimeInterval) -> CGFloat? {
        let after = elapsed - Self.drawDuration
        guard after > 0 else { return nil }
        return CGFloat((after / Self.lapDuration).truncatingRemainder(dividingBy: 1))
    }

    // MARK: - Layers

    @ViewBuilder
    private func trace(unit: CGFloat, draw: CGFloat, pursuit: CGFloat?) -> some View {
        let shape = CircuitShape(pathData: pathData)

        ZStack {
            // 1. Unlit tube
            shape
                .stroke(
                    Color.white.opacity(0.10),
                    style: StrokeStyle(lineWidth: 1.4 * unit, lineCap: .round, lineJoin: .round)
                )

            // 2. Glow
            shape
                .trim(from: 0, to: draw)
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 5 * unit, lineCap: .round, lineJoin: .round)
                )
                .blur(radius: 2.2 * unit)
                .opacity(0.55)

            // 3. Lit line
            shape
                .trim(from: 0, to: draw)
                .stroke(
                    Color.white,
                    style: StrokeStyle(lineWidth: 1.5 * unit, lineCap: .round, lineJoin: .round)
                )

            // 4. Circulating dot
            if let pursuit {
                dot(shape: shape, phase: pursuit, unit: unit)
                    // 400ms fade-in, so the dot arrives rather than appears.
                    .transition(.opacity)
            }
        }
    }

    /// The dot is a short trimmed segment travelling around the lap. When the
    /// segment straddles the start line it has to be drawn as two pieces —
    /// `trim` does not wrap.
    @ViewBuilder
    private func dot(shape: CircuitShape, phase: CGFloat, unit: CGFloat) -> some View {
        let end = phase + Self.dotLength

        ZStack {
            segment(shape: shape, from: phase, to: min(end, 1), unit: unit)

            if end > 1 {
                segment(shape: shape, from: 0, to: end - 1, unit: unit)
            }
        }
    }

    @ViewBuilder
    private func segment(
        shape: CircuitShape,
        from: CGFloat,
        to: CGFloat,
        unit: CGFloat
    ) -> some View {
        ZStack {
            shape
                .trim(from: from, to: to)
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 7 * unit, lineCap: .round)
                )
                .blur(radius: 2.2 * unit)

            shape
                .trim(from: from, to: to)
                .stroke(
                    Color.white,
                    style: StrokeStyle(lineWidth: 3.2 * unit, lineCap: .round)
                )
        }
    }
}

#Preview {
    CircuitTrace(pathData: NotchData.load().circuit.path)
        .frame(width: 160, height: 160)
        .padding(40)
        .background(Color.black)
}
