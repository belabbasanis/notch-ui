//
//  NotchViewModel.swift
//
//  The state machine. One per screen.
//
//  Two independent axes, deliberately:
//
//    presentation — collapsed / expanded.  Geometry. Driven by hover, tap and
//                   the pull gesture. What the user is doing.
//    phase        — dormant / live.        Content. Driven by the clock and
//                   the timing feed. What the world is doing.
//
//  They are orthogonal: a session can go live while the notch is expanded, and
//  the user can collapse it again without ending the session. Collapsing the
//  two into one enum, or tracking the second with booleans, is how the notch
//  apps this is modelled on ended up with 600-line views driven by a dozen
//  interacting flags.
//
//  The collapsed *size* is a function of phase — dormant sits at the physical
//  notch, live widens to fit a phase badge, a clock and the bubble pair.
//

import AppKit
import Combine
import SwiftUI

enum NotchPresentation {
    case collapsed
    case expanded
}

/// What the notch has to say. Add cases here rather than adding booleans.
enum NotchPhase: Equatable {
    /// Nothing is running. Next race, countdown, championship top three.
    case dormant

    /// A qualifying session is under way.
    case live(QualifyingState)
}

@MainActor
final class NotchViewModel: ObservableObject {

    @Published private(set) var presentation: NotchPresentation = .collapsed
    @Published private(set) var phase: NotchPhase = .dormant

    /// Which project is currently on stage when expanded. Advances with a
    /// wrap on tap while `.expanded`; persists across close/reopen so the
    /// user lands back on whatever they were last looking at.
    @Published private(set) var slideIndex: Int = 0

    /// Total slides in the carousel. Currently 1 — the grass field only.
    /// The F1 slide (index 1 in NotchContentView) is parked while the grass
    /// gets optimised; restore by bumping this back to 2.
    static let slideCount = 1

    /// The screen this instance is bound to. Nil means "wherever we launched".
    @Published var screenUUID: String?

    /// Physical notch size for the bound screen. Cached because it is read on
    /// every layout pass.
    @Published private(set) var physicalNotchSize: CGSize

    /// Live rubber-band value from the pan gesture, in points. Drives a scale
    /// effect anchored to the top edge.
    @Published var gestureProgress: CGFloat = 0

    /// Soft grass ambient bed — fades in on expand, loops with a fade seam,
    /// fades out on collapse. Owned here so every open path (hover / pull /
    /// tap) hits the same start/stop without the view layer caring.
    private let grassAmbient = GrassAmbientAudio()

    // MARK: Animation
    //
    // The view model owns every presentation/phase animation: all mutations
    // go through withAnimation here, and views must NOT add their own
    // `.animation(value:)` for these values. Two drivers for the same change
    // means one of them silently wins — which is how the reduced-motion
    // branch ended up dead and gesture velocity had nowhere to go.

    /// Mirrors `accessibilityReduceMotion`; the owning view keeps it current.
    /// When set, every presentation/phase spring collapses to a short,
    /// non-vestibular ease (apple-design skill §14).
    var reduceMotion = false

    /// Asymmetric springs. This is most of what makes the motion read as
    /// "Apple": a little overshoot on the way open, critically damped (no
    /// bounce at all) on the way closed.
    static let openAnimation = Animation.spring(response: 0.42, dampingFraction: 0.80)
    static let closeAnimation = Animation.spring(response: 0.45, dampingFraction: 1.00)

    /// Used for hover and gesture tracking, where the user is still in contact
    /// and the motion should feel directly coupled to input.
    static let interactiveAnimation = Animation.interactiveSpring(
        response: 0.38, dampingFraction: 0.80, blendDuration: 0
    )

    /// Phase changes are not user-initiated, so they get Grid Atlas' standard
    /// spring rather than the open/close pair — the notch is reacting to the
    /// world, not responding to a press.
    static let phaseAnimation = F1Theme.spring

    /// Reduced-motion stand-in for all of the above.
    static let reducedMotionAnimation = Animation.easeInOut(duration: 0.20)

    /// Spring for one presentation change. A pull gesture hands its release
    /// velocity in so the spring continues at the finger's exact speed
    /// (apple-design skill §5) — normalised against the height travel, the
    /// axis the gesture moves along. `duration`/`bounce` here are the same
    /// curves as `openAnimation`/`closeAnimation` (bounce = 1 − damping).
    private func presentationAnimation(opening: Bool, velocity: CGFloat?) -> Animation {
        if reduceMotion { return Self.reducedMotionAnimation }
        guard let velocity, velocity != 0 else {
            return opening ? Self.openAnimation : Self.closeAnimation
        }
        let travel = NotchMetrics.openSize.height - collapsedSize.height
        let toTarget = opening ? travel : -travel
        let relativeVelocity = toTarget != 0 ? velocity / toTarget : 0
        return .interpolatingSpring(
            duration: opening ? 0.42 : 0.45,
            bounce: opening ? 0.20 : 0,
            initialVelocity: relativeVelocity
        )
    }

    // MARK: Derived geometry

    var isLive: Bool {
        if case .live = phase { return true }
        return false
    }

    /// Collapsed width. Dormant hugs the physical notch; live widens by the
    /// two ears needed for the badge, clock and bubble.
    var collapsedSize: CGSize {
        guard isLive else { return physicalNotchSize }
        return CGSize(
            width: physicalNotchSize.width + NotchMetrics.liveEarWidth * 2,
            height: physicalNotchSize.height
        )
    }

    var size: CGSize {
        presentation == .expanded ? NotchMetrics.openSize : collapsedSize
    }

    var topRadius: CGFloat {
        presentation == .expanded ? NotchMetrics.openRadii.top : NotchMetrics.closedRadii.top
    }

    var bottomRadius: CGFloat {
        presentation == .expanded ? NotchMetrics.openRadii.bottom : NotchMetrics.closedRadii.bottom
    }

    // MARK: Lifecycle

    init(screenUUID: String? = nil) {
        self.screenUUID = screenUUID
        self.physicalNotchSize = closedNotchSize(screenUUID: screenUUID)
    }

    // MARK: Presentation

    /// `velocity` is the gesture's release velocity in pt/s (positive =
    /// downward), when a gesture is what triggered the change. Hover and
    /// tap pass nothing and get the stock spring.
    func expand(velocity: CGFloat? = nil) {
        guard presentation != .expanded else { return }
        withAnimation(presentationAnimation(opening: true, velocity: velocity)) {
            presentation = .expanded
        }
        grassAmbient.start()
    }

    func collapse(velocity: CGFloat? = nil) {
        guard presentation != .collapsed else { return }
        withAnimation(presentationAnimation(opening: false, velocity: velocity)) {
            presentation = .collapsed
            gestureProgress = 0
        }
        grassAmbient.stop()
    }

    func toggle() {
        presentation == .expanded ? collapse() : expand()
    }

    // MARK: Slides

    /// Advance to the next slide, wrapping. Used as the tap action while
    /// expanded. `F1Theme.swap` is the "readout swap" curve from Grid Atlas —
    /// a short, decisive ease that reads as intentional rather than springy.
    func advanceSlide() {
        withAnimation(reduceMotion ? Self.reducedMotionAnimation : F1Theme.swap) {
            slideIndex = (slideIndex + 1) % Self.slideCount
        }
    }

    // MARK: Phase

    /// Applied from the session feed. Animated because the collapsed pill
    /// physically changes width when a session starts, and that should read as
    /// the notch reacting rather than as a layout glitch.
    func apply(_ newPhase: NotchPhase) {
        guard newPhase != phase else { return }
        withAnimation(reduceMotion ? Self.reducedMotionAnimation : Self.phaseAnimation) {
            phase = newPhase
        }
    }

    /// Call after a display reconfiguration so the collapsed pill matches the
    /// notch of whatever screen we ended up on.
    func refreshMetrics(screenUUID: String?) {
        self.screenUUID = screenUUID
        self.physicalNotchSize = closedNotchSize(screenUUID: screenUUID)
    }

    // MARK: - Demo cycling

    #if DEBUG

    /// Called before a demo state is applied, so the owner can detach any
    /// running feed — otherwise its next tick overwrites what was just picked.
    var onEnterDemo: (() -> Void)?

    private var demoIndex = 0

    /// Dormant, then every synthetic state, then back to dormant.
    private var demoStates: [NotchPhase] {
        [.dormant] + QualifyingState.previewAll.map { .live($0.state) }
    }

    /// Name of the state a further tap would land on. Useful when wiring this
    /// to anything that wants to label itself.
    var currentDemoName: String {
        demoIndex == 0 ? "Dormant" : QualifyingState.previewAll[demoIndex - 1].name
    }

    /// Step to the next synthetic state.
    ///
    /// Debug-only: these carry invented lap times, and a release build must
    /// never be one tap away from showing them.
    func cycleDemoState() {
        onEnterDemo?()
        demoIndex = (demoIndex + 1) % demoStates.count
        apply(demoStates[demoIndex])
    }

    #endif
}
