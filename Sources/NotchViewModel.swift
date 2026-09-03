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
    /// Nothing is running and nothing has recently finished. Next race,
    /// countdown, championship top three.
    case dormant

    /// Waiting on OpenF1 — the hover-open surface is the loading art.
    case loading

    /// A session is under way — practice or qualifying.
    case live(SessionState)

    /// The most recent session of this weekend has finished. Its
    /// classification stands until the next one starts, because "the sprint
    /// qualifying you just watched" is more use than a countdown to Sunday.
    case result(SessionResultState)
}

/// Which binding of the terminal grid is on screen.
///
/// The two Figma frames (`1036:5124`, `1037:5310`) are the same table read
/// two ways: the top of the order, and the drop zone. During Q1 and Q2 both
/// are worth seeing and neither is worth losing, so the panel alternates
/// rather than choosing.
enum TerminalTableView: Int, Equatable {
    /// The order. Who is quick.
    case standings

    /// The cut position downwards. Who is going out. Live qualifying only.
    case eliminations

    /// Lap-time traces for the top five. Ended sessions only — while one is
    /// running the order matters more than the pace history.
    case chart
}

@MainActor
final class NotchViewModel: ObservableObject {

    @Published private(set) var presentation: NotchPresentation = .collapsed
    @Published private(set) var phase: NotchPhase = .dormant

    /// Which project is currently on stage when expanded. Advances with a
    /// wrap on tap while `.expanded`; persists across close/reopen so the
    /// user lands back on whatever they were last looking at.
    @Published private(set) var slideIndex: Int = 0

    /// Total slides in the carousel. F1 only for now — grass is parked.
    /// Restore grass as slide 1 by bumping this to 2 and re-adding the case
    /// in `NotchContentView.expandedSlide`.
    static let slideCount = 1

    /// The screen this instance is bound to. Nil means "wherever we launched".
    @Published var screenUUID: String?

    /// Physical notch size for the bound screen. Cached because it is read on
    /// every layout pass.
    @Published private(set) var physicalNotchSize: CGSize

    /// Live rubber-band value from the pan gesture, in points. Drives a scale
    /// effect anchored to the top edge.
    @Published var gestureProgress: CGFloat = 0

    /// Whether the island is currently standing in for the sign-in form.
    /// Mirrored from the view, which owns the auth observation — the same
    /// arrangement as `reduceMotion`. Needed here because the form is not the
    /// terminal screen and must not open the island to its size.
    @Published private(set) var requiresSignIn = false

    /// Which binding of the terminal grid the expanded panel is showing.
    /// Only meaningful while a segment can eliminate anyone; otherwise it is
    /// pinned to `.standings` and the rotation never starts.
    @Published private(set) var tableView: TerminalTableView = .standings

    /// True while the pointer is over the scrolling list. Suspends the
    /// rotation so the sheet is not pulled out from under someone reading it,
    /// and disables the collapse-drag so it does not fight the scroll.
    @Published private(set) var isBrowsingList = false

    /// True while hover-open is showing the loading art. Always starts on
    /// expand (unless sign-in is up), holds for Loading A's 2s entrance,
    /// then yields to live/result. Owned here so the handoff uses the VM
    /// transaction, not a view-side `.animation(value:)`.
    @Published private(set) var showsLoadingIntro = false

    /// Figma `1075:2870` loop. Reduced motion skips the dwell.
    private static let loadingIntroDuration: Duration = .seconds(2)

    private var loadingIntroTask: Task<Void, Never>?

    /// Soft grass ambient bed — only while the grass slide is on stage.
    /// F1-only for now, so expand/collapse no longer starts it; keep the
    /// instance so re-enabling grass is a one-line restore.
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

    /// Rows changing position in the timing grid.
    ///
    /// Bounce 0.1, not `F1Theme.spring`'s 0.22: bounce belongs to
    /// drag-to-dismiss and playful interactions, and a timing sheet is
    /// neither. Five rows overshooting their slots reads as toy-like on a
    /// surface whose whole personality is "instrument". Scoped to the grid
    /// rather than applied to `phaseAnimation`, because the collapsed pill
    /// widening when a session starts IS the notch reacting to the world and
    /// should keep its character.
    static let reorderAnimation = Animation.spring(duration: 0.5, bounce: 0.1)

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
        let travel = expandedSize.height - collapsedSize.height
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

    /// Whether the collapsed pill has anything to put in its ears — a running
    /// session or a finished one. Only a true dormant notch hugs the hardware.
    /// Always true now: `NotchPill` puts the F1 mark in the left ear in every
    /// phase, so there is no state where the island can hug the bare cutout.
    var hasSessionContent: Bool { true }

    /// Collapsed width. Dormant hugs the physical notch; live widens by the
    /// two ears needed for the badge, clock and bubble.
    var collapsedSize: CGSize {
        guard hasSessionContent else { return physicalNotchSize }
        return CGSize(
            width: physicalNotchSize.width + NotchMetrics.liveEarWidth * 2,
            height: physicalNotchSize.height
        )
    }

    /// What the island opens to. One size for every state — loading, live,
    /// result, dormant and sign-in — so the island never resizes under the
    /// content; it only morphs between closed and open. Each panel fits
    /// itself to this budget (`TerminalLayout` derives its inset and row
    /// count from it).
    var expandedSize: CGSize { NotchMetrics.openSize }

    var size: CGSize {
        presentation == .expanded ? expandedSize : collapsedSize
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
            if !requiresSignIn { showsLoadingIntro = true }
        }
        syncTableRotation()
        scheduleLoadingIntroEnd()
    }

    func collapse(velocity: CGFloat? = nil) {
        guard presentation != .collapsed else { return }
        cancelLoadingIntro()
        withAnimation(presentationAnimation(opening: false, velocity: velocity)) {
            presentation = .collapsed
            gestureProgress = 0
            showsLoadingIntro = false
        }
        syncTableRotation(reset: true)
        grassAmbient.stop()
    }

    func toggle() {
        presentation == .expanded ? collapse() : expand()
    }

    private func scheduleLoadingIntroEnd() {
        cancelLoadingIntro()
        guard showsLoadingIntro else { return }
        let wait: Duration = reduceMotion ? .milliseconds(200) : Self.loadingIntroDuration
        loadingIntroTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: wait)
            guard let self, !Task.isCancelled else { return }
            withAnimation(self.reduceMotion ? Self.reducedMotionAnimation : F1Theme.swap) {
                self.showsLoadingIntro = false
            }
        }
    }

    private func cancelLoadingIntro() {
        loadingIntroTask?.cancel()
        loadingIntroTask = nil
    }

    /// Called from the panel as the pointer enters and leaves the list.
    /// Restarts the rotation on exit so the cadence resumes from a full dwell
    /// rather than firing immediately.
    func setBrowsingList(_ browsing: Bool) {
        guard browsing != isBrowsingList else { return }
        isBrowsingList = browsing
        syncTableRotation()
    }

    /// Set from the view when the auth state changes. Animated here rather
    /// than at the call site because it moves `expandedSize`, and every
    /// mutation that moves geometry is the view model's to animate.
    func setRequiresSignIn(_ value: Bool) {
        guard value != requiresSignIn else { return }
        withAnimation(reduceMotion ? Self.reducedMotionAnimation : Self.phaseAnimation) {
            requiresSignIn = value
        }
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

    // MARK: Terminal table
    //
    // The standings/elimination alternation. Owned here rather than by the
    // panel for the same reason every other animated mutation is: the view
    // must not run a second `.animation(value:)` against the same state, or
    // one driver silently wins and the reduced-motion branch goes dead.

    /// How long each binding holds before the other takes over.
    private static let tableRotationInterval: Duration = .seconds(6)

    private var tableRotation: Task<Void, Never>?

    /// True when there is a second binding worth rotating to — i.e. somebody
    /// can still be eliminated. Q3, practice and races have no drop zone, so
    /// the panel simply shows the standings and nothing moves.
    var alternatesTable: Bool {
        guard presentation == .expanded, !isBrowsingList else { return false }
        switch phase {
        case .live(let session):  return session.cut != nil
        case .result(let result): return !result.traces.isEmpty
        case .dormant, .loading:  return false
        }
    }

    /// What `standings` alternates with, which depends on what the notch is
    /// looking at: the drop zone during a segment that can still eliminate
    /// somebody, the lap chart once the session is over.
    private var alternateView: TerminalTableView {
        switch phase {
        case .live:              return .eliminations
        case .result:            return .chart
        case .dormant, .loading: return .standings
        }
    }

    private func nextTableView() -> TerminalTableView {
        tableView == .standings ? alternateView : .standings
    }

    /// Flip to the other binding. Also used as the expanded tap action, which
    /// is why it restarts the timer: a deliberate switch should get a full
    /// dwell, not whatever was left of the current one.
    func advanceTableView() {
        guard alternatesTable else { return }
        withAnimation(reduceMotion ? Self.reducedMotionAnimation : F1Theme.swap) {
            tableView = nextTableView()
        }
        startTableRotation()
    }

    /// (Re)start the 6s cadence. Cheap to call repeatedly — it cancels first.
    private func startTableRotation() {
        stopTableRotation()
        guard alternatesTable else { return }
        tableRotation = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tableRotationInterval)
                guard !Task.isCancelled, let self, self.alternatesTable else { return }
                withAnimation(self.reduceMotion ? Self.reducedMotionAnimation : F1Theme.swap) {
                    self.tableView = self.nextTableView()
                }
            }
        }
    }

    private func stopTableRotation() {
        tableRotation?.cancel()
        tableRotation = nil
    }

    /// Called whenever something that decides `alternatesTable` has changed.
    /// Collapsing also resets to the standings, so reopening the island always
    /// starts from the top of the order rather than mid-cycle.
    private func syncTableRotation(reset: Bool = false) {
        if reset { tableView = .standings }
        alternatesTable ? startTableRotation() : stopTableRotation()
    }

    // MARK: Phase

    /// Applied from the session feed. Animated because the collapsed pill
    /// physically changes width when a session starts, and that should read as
    /// the notch reacting rather than as a layout glitch.
    func apply(_ newPhase: NotchPhase) {
        guard newPhase != phase else { return }
        let couldAlternate = alternatesTable
        withAnimation(reduceMotion ? Self.reducedMotionAnimation : Self.phaseAnimation) {
            phase = newPhase
        }
        // Reset only when the drop zone appears or disappears — a poll that
        // merely reorders the sheet must not yank the reader back to the
        // standings mid-cycle.
        syncTableRotation(reset: couldAlternate != alternatesTable)
    }

    /// Call after a display reconfiguration so the collapsed pill matches the
    /// notch of whatever screen we ended up on.
    func refreshMetrics(screenUUID: String?) {
        self.screenUUID = screenUUID
        self.physicalNotchSize = closedNotchSize(screenUUID: screenUUID)
        // The expanded header's top inset is sized to the cutout, so it has to
        // be re-measured too — otherwise the island keeps the old display's
        // clearance after being moved.
        TerminalLayout.invalidateNotchClearance()
    }

    // MARK: - Demo cycling

    #if DEBUG

    /// Called before a demo state is applied, so the owner can detach any
    /// running feed — otherwise its next tick overwrites what was just picked.
    var onEnterDemo: (() -> Void)?

    private var demoIndex = 0

    /// Dormant, then every synthetic state, then back to dormant.
    private var demoStates: [NotchPhase] {
        [.loading, .dormant] + SessionState.previewAll.map { .live($0.state) }
    }

    /// Name of the state a further tap would land on. Useful when wiring this
    /// to anything that wants to label itself.
    var currentDemoName: String {
        demoIndex == 0 ? "Loading" : demoIndex == 1 ? "Dormant" : SessionState.previewAll[demoIndex - 2].name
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
