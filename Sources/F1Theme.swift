//
//  F1Theme.swift
//
//  The design tokens and motion rules carried over from Grid Atlas.
//
//  The components themselves don't cross the React/SwiftUI boundary, but the
//  rules do, and they are the part worth keeping consistent. Sources:
//  `app/globals.css` for the curves and palette, and the motion table in the
//  project README (derived from Emil Kowalski's design-engineering skill).
//

import SwiftUI

enum F1Theme {

    // MARK: - Palette
    //
    // Grid Atlas runs light and dark. The notch is always over a dark
    // background, so only the dark half of each pair is carried over.

    /// `--color-f1` from globals.css.
    static let f1 = Color(hex: "#e10600")

    /// The brighter red the circuit trace is lit with — `CircuitTrace`'s
    /// default `color` prop, not the brand red.
    static let neon = Color(hex: "#ff2d20")

    /// zinc-50. Primary text.
    static let ink = Color(hex: "#fafafa")

    /// zinc-400. Secondary text.
    static let inkMuted = Color(hex: "#a1a1aa")

    /// zinc-800. Borders and raised surfaces.
    static let line = Color(hex: "#27272a")

    // MARK: - Type
    //
    // Grid Atlas uses Geist Sans for UI and Geist Mono for round numbers,
    // labels and the countdown. Geist is not a system font on macOS: to match
    // exactly, add the Geist .otf files to the target and swap these for
    // `.custom("Geist", size:)`. Until then these are the closest system
    // equivalents — SF for UI, SF Mono for figures.

    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Monospaced, for anything numeric. Round numbers, points, countdown.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    // MARK: - Motion
    //
    // Straight from the README's motion table. The reasons are worth keeping
    // attached to the values.

    /// Interruptible transitions. Springs keep velocity when interrupted,
    /// which matters anywhere the user can spam the input.
    /// Bounce stays inside the subtle 0.1–0.3 band.
    static let spring = Animation.spring(duration: 0.5, bounce: 0.22)

    /// Readout swaps. Under 300ms, and a stronger curve than the built-in
    /// easings, which are too weak to feel intentional.
    /// Equivalent to `cubic-bezier(0.23, 1, 0.32, 1)`.
    static let swap = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.24)

    /// Press feedback. Buttons must feel responsive to press.
    static let press = Animation.easeOut(duration: 0.15)
    static let pressScale: CGFloat = 0.94

    /// Stagger between list rows on entrance.
    static let rowStagger: TimeInterval = 0.045
}

// MARK: - Entrance

/// The blur-slide entrance Grid Atlas gets from motion-primitives'
/// `AnimatedGroup`, expressed as a SwiftUI transition.
///
/// Scales from 0.94, never from 0 — nothing in the real world appears from
/// nothing.
extension AnyTransition {
    static var f1Row: AnyTransition {
        .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.94, anchor: .leading))
                .combined(with: .offset(y: 6)),
            removal: .opacity
        )
    }
}
