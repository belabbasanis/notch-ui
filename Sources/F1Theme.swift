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

import AppKit
import CoreText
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

// MARK: - Terminal design system
//
// The Figma "Big Notch" frames (Bermuda-DPT 1036:5124 / 1037:5310) render the
// expanded island as a piece of timing-screen hardware: a near-black screen,
// hairline dotted rules, and data in inverted chips. That is a different
// vocabulary from the Grid Atlas tokens above — those describe a web app's
// light/dark surfaces — so it gets its own namespace rather than being forced
// through `ink`/`inkMuted`, which mean something else.
//
// Every value here is lifted from the Figma frames verbatim. The odd decimals
// are real: the whole design is authored at a 0.8138 scale, so a 12pt type
// ramp lands on 9.765 and a 24pt pad lands on 19.531. They are kept exact
// rather than rounded, because rounding each one independently is what makes
// a seven-column grid stop lining up with its own header.

extension F1Theme {

    enum Terminal {

        // MARK: Palette

        /// Screen body. Also the ink inside every inverted chip — the chips
        /// are the screen colour punched out of a light fill, not black text.
        static let screen = Color(hex: "#040508")

        /// Primary readout: driver names, the focused position, circuit name.
        static let text = Color.white

        /// Everything the eye should skip on the way to the numbers that
        /// matter — teams, unremarkable sector times, muted positions.
        static let muted = Color(hex: "#96b6cb")

        /// Gap to the leader. Warm, because a gap is a deficit.
        static let deficit = Color(hex: "#ff5f40")

        /// The healthy-countdown green. Session clock while running, and the
        /// next-event countdown.
        static let ok = Color(hex: "#3af28b")

        /// Session-best sector. The broadcast purple.
        static let best = Color(hex: "#b799ff")

        /// LIVE badge stroke and fill, and the clock once it has stopped.
        static let live = Color(hex: "#ff1744")

        // MARK: Chips
        //
        // Figma `1043:3738` ("Big Notch - Original") reverses the gradient
        // experiment in `1040:21594`. Chips are SOLID again, and only the two
        // that carry a result are chips at all — the column headers dropped
        // their fill entirely and became plain 60% white text.
        //
        // That is what makes the table read: three filled cells on a screen of
        // plain type, rather than twelve competing translucent panels.

        /// Column headers. No fill, just recessed type.
        static let headerLabel = Color.white.opacity(0.6)

        /// POLE, and anything else marking the leader. Solid white with the
        /// screen colour punched out of it — the one true inverted cell left.
        static let leaderChip = Color.white

        /// Session-best sector. The solid end of what used to be a gradient.
        static let bestChip = Color(hex: "#570fff")

        /// `ELI` in the elimination view.
        ///
        /// Not specified in `1043:3738`, which only shows the standings. It is
        /// derived the same way the purple was: that gradient ran
        /// `#9162ff -> #570fff` and resolved to its END colour, so the ELI
        /// gradient `#ff5f40 -> #d10000` resolves to `#d10000`. If the design
        /// later says otherwise, this is the one value to change.
        static let eliminatedChip = Color(hex: "#d10000")

        /// Figma specifies `inset 0 0 16.275 rgba(0,0,0,0.2)` on every chip.
        /// A chip is ~16pt tall, so a 16.275pt inner blur from all four edges
        /// overlaps across the whole face and resolves to a near-uniform
        /// darkening. Reproduced as a flat overlay: visually equivalent, and
        /// it avoids a per-chip blur pass on a surface that morphs every time
        /// the island opens.
        static let chipInnerShadow = Color.black.opacity(0.08)

        // MARK: Motion

        /// A chip arriving on a cell that held plain text: a session-best
        /// sector, or POLE changing hands. Kowalski's "pop in" — the one
        /// place on this screen where visible bounce is earned, because a
        /// session-best is rare and his frequency table only allows delight
        /// for rare moments. 0.3 is the top of the 0.1-0.3 band.
        static let chipArrival = Animation.spring(duration: 0.2, bounce: 0.3)

        /// The LIVE badge's idle pulse. Opacity only, and slow: this sits at
        /// the top of the screen for a whole session, so it has to read as a
        /// heartbeat rather than as something demanding attention.
        static let livePulse = Animation.easeInOut(duration: 1.8)
            .repeatForever(autoreverses: true)

        /// shadcn `shimmer`: one sweep of a highlight band across type.
        /// Linear, 2s, 20° — constant motion, not a UI transition, so it
        /// sits outside the sub-300ms budget. Disabled under reduced motion.
        static let shimmerDuration: TimeInterval = 2
        static let shimmerAngle: Double = 20

        /// Entrance stagger for the grid's rows. 30ms, the bottom of the
        /// 30-80ms band, because the island opens on hover — that frequency
        /// tier wants motion reduced, not elaborated. Five rows is a 120ms
        /// tail, comfortably inside the 0.42s open spring.
        static let gridStagger: TimeInterval = 0.030

        /// The halo below the panel — Figma's `Ellipse 2`, a soft grey lift
        /// under the lower half of the screen.
        static let halo = Color(hex: "#42424a")

        /// The dotted rules between bands. Sampled from the Figma's own
        /// separator asset, which is far darker and cooler than `muted` — a
        /// rule at text weight would compete with the data it separates.
        static let rule = Color(hex: "#163842")

        /// The session badge beside the circuit name lost its fill in
        /// `1043:3738` — it is plain white type now, spaced by its padding
        /// rather than boxed.

        // MARK: Type
        //
        // IBM Plex Mono carries the circuit name only; JetBrains Mono carries
        // every other string on the screen. Both are bundled (see
        // `registerBundledFonts`) and both fall back to the system monospaced
        // face if registration failed, so a packaging mistake degrades to
        // "wrong face" rather than "wrong metrics and a blank panel".

        /// JetBrains Mono. `weight` maps onto the three bundled cuts.
        static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
            let name: String
            switch weight {
            case .bold, .heavy, .black, .semibold: name = "JetBrainsMono-Bold"
            case .regular, .light, .thin, .ultraLight: name = "JetBrainsMono-Regular"
            default: name = "JetBrainsMono-Medium"
            }
            guard isAvailable(name) else {
                return .system(size: size, weight: weight, design: .monospaced)
            }
            return .custom(name, fixedSize: size)
        }

        /// IBM Plex Mono Regular. One string uses it; it is bundled anyway
        /// because substituting JetBrains there loses the wider, softer
        /// counters that make the circuit name read as a title.
        static func title(_ size: CGFloat) -> Font {
            guard isAvailable("IBMPlexMono-Regular") else {
                return .system(size: size, weight: .regular, design: .monospaced)
            }
            return .custom("IBMPlexMono-Regular", fixedSize: size)
        }

        /// `.custom(_:fixedSize:)` silently falls back to the system font when
        /// the family is missing, which hides a packaging bug behind type that
        /// is merely slightly wrong. Checking first means the fallback is a
        /// deliberate monospaced face at the same size instead.
        private static func isAvailable(_ postScriptName: String) -> Bool {
            registerBundledFonts()
            return NSFont(name: postScriptName, size: 12) != nil
        }
    }

    // MARK: Font registration
    //
    // Registered from code rather than declared with `ATSApplicationFontsPath`
    // because the target generates its Info.plist (`GENERATE_INFOPLIST_FILE`),
    // so there is no plist to add the key to. Registering here also keeps the
    // font list next to the code that names the faces.

    private static let fontRegistration: Void = {
        let bundle = Bundle.main
        let urls = ["JetBrainsMono-Regular", "JetBrainsMono-Medium",
                    "JetBrainsMono-Bold", "IBMPlexMono-Regular"]
            .compactMap { bundle.url(forResource: $0, withExtension: "ttf") }

        guard !urls.isEmpty else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true) { _, _ in false }
    }()

    /// Idempotent — the work happens once, on the first call, via the `let`.
    static func registerBundledFonts() { _ = fontRegistration }
}
