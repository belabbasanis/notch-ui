//
//  MaterializeTransition.swift
//
//  A transition that treats the arriving view as a physical material coming
//  into focus, rather than a plain opacity fade. Blur radius, scale and
//  opacity all interpolate together so the surface reads as a real material
//  arriving/departing.
//
//  This is the Apple design guideline from `.agents/skills/apple-design`
//  (§12 Materials & depth):
//
//     "Materialize, don't just fade. For glass/blur surfaces, animate blur
//      radius and scale together on enter/exit, so the surface reads as
//      a real material arriving rather than a plain opacity fade."
//
//  The `anchor` parameter defaults to `.top` because that's where our notch
//  originates — the physical notch on the screen edge. Anchoring the scale
//  to the source keeps the spatial relationship obvious (§7 Spatial
//  consistency — "anchor interactions to their source").
//

import SwiftUI

/// Composable modifier used as both the `active` (mid-transition) and
/// `identity` (settled) endpoints of a materialize transition. All three
/// properties interpolate together so a single spring drives the whole
/// arrival — blur clearing, scale settling, opacity coming up.
struct MaterializeModifier: ViewModifier {
    /// Gaussian blur radius in points. `0` at identity; the arriving
    /// surface starts at a positive radius and clears as it settles.
    var blur: CGFloat
    /// Full at identity, `0` at the arrival/departure endpoint.
    var opacity: Double
    /// `1` at identity. Values below `1` read as "smaller than final"
    /// during the transition, which combines with the blur clearing to
    /// give a "coming into focus" feel.
    var scale: CGFloat
    /// Origin the scale grows/shrinks around.
    var anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: anchor)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

extension AnyTransition {
    /// Materialize a glass / translucent surface on enter and exit. Instead
    /// of a plain opacity fade, blur, scale and opacity all interpolate
    /// together so the view reads as a physical material arriving into
    /// focus rather than an image being cross-faded.
    ///
    /// Defaults are tuned for the notch's open/close chrome:
    ///   - `anchor: .top` — grows out of the physical notch on the screen edge
    ///   - `blur: 14`     — enough to read as material-not-yet-settled, not so much it strobes
    ///   - `scale: 0.86`  — subtle "pop" of size that reads as arriving into place
    ///
    /// Callers rendering a smaller interior element (e.g. a slide swap
    /// inside the already-open notch) should pass a smaller blur (~6) and
    /// a more restrained scale (~0.96) so the effect matches the smaller
    /// travel distance.
    static func materialize(
        anchor: UnitPoint = .top,
        blur: CGFloat = 14,
        scale: CGFloat = 0.86
    ) -> AnyTransition {
        .modifier(
            active: MaterializeModifier(blur: blur, opacity: 0, scale: scale, anchor: anchor),
            identity: MaterializeModifier(blur: 0, opacity: 1, scale: 1, anchor: anchor)
        )
    }
}
