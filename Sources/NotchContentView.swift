//
//  NotchContentView.swift
//
//  The SwiftUI content living inside the fixed transparent window.
//
//  Layout contract: everything is top-aligned and only the notch body is
//  hit-testable. The rest of the canvas must stay empty, or the invisible
//  700x320 window will swallow clicks meant for apps underneath.
//
//  Routing is a two-dimensional switch — presentation against phase — and
//  that is deliberate. Every new thing the notch can show becomes a case here,
//  not another boolean on the view model.
//

import AppKit
import SwiftUI

@MainActor
struct NotchContentView: View {

    @EnvironmentObject private var vm: NotchViewModel

    let data: NotchData

    @ObservedObject private var auth = OpenF1Auth.shared
    @State private var isHovering = false
    @State private var hoverTask: Task<Void, Never>?

    // Accessibility signals per `.agents/skills/apple-design` §14. We branch
    // transitions and the glass fill on these so users who ask the system for
    // less motion / less transparency get a gentler equivalent, not the same
    // vestibular effect with a different label.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// How long the pointer must rest on the collapsed notch before it opens.
    /// Below ~0.2s this fires constantly as the pointer crosses the menu bar.
    private let hoverOpenDelay: Duration = .milliseconds(280)

    /// Grace period after the pointer leaves before collapsing, so travelling
    /// between two controls inside the open notch does not dismiss it.
    private let hoverCloseDelay: Duration = .milliseconds(120)

    var body: some View {
        VStack(spacing: 0) {
            notchBody
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Body

    private var notchBody: some View {
        Group {
            if #available(macOS 26.0, *), !reduceTransparency {
                liquidGlassIsland
            } else {
                classicChrome
            }
        }
        // "Bigger surfaces should read as thicker" (design skill §12).
        .shadow(color: shadowColor, radius: shadowRadius, x: 0, y: shadowY)
        .scaleEffect(gestureScale, anchor: .top)
        .animation(NotchViewModel.interactiveAnimation, value: vm.gestureProgress)
        .contentShape(Rectangle())
        .onHover(perform: handleHover)
        .modifier(IslandInputGestures(
            // NOT gated on `isBrowsingList`. Trackpad scrolling arrives as
            // scroll-wheel events, which a `DragGesture` never sees, so the
            // pull gesture and the list's scroll cannot conflict — that was
            // only true of the `ScrollView` this replaced.
            enabled: !showsSignIn,
            onTap: handleTap,
            pull: pullGesture
        ))
        .onAppear {
            vm.reduceMotion = reduceMotion
            vm.setRequiresSignIn(showsSignIn)
        }
        .onChange(of: reduceMotion) { vm.reduceMotion = reduceMotion }
        .onChange(of: showsSignIn) { _, needsInput in
            vm.setRequiresSignIn(needsInput)
            if needsInput {
                AppDelegate.current?.focusNotch()
            } else {
                AppDelegate.current?.releaseNotchFocus()
            }
        }
    }

    // MARK: - Motion tokens
    //
    // Everything that describes HOW the notch moves in and out of state lives
    // here, in one place, so a design change is a token change — not a hunt
    // through the view body.
    //
    // Presentation and phase changes are animated by the view model's
    // withAnimation transactions — there is deliberately NO
    // `.animation(value:)` for them here. Two drivers for the same change
    // means one silently wins: the view-side modifier was overriding the
    // VM's transaction, which killed both the reduced-motion ease and any
    // gesture velocity handed to the spring. The only view-side animation is
    // the interactive spring on `gestureProgress`, which smooths raw pointer
    // input while the user is still in contact.

    /// Transition for the collapsed pill <-> expanded panel content swap.
    /// Materialize (blur + scale + opacity together, anchored to the notch),
    /// not a bare fade — apple-design §12: a surface should arrive like a
    /// material coming into focus. No horizontal offset: offsets are what
    /// read as a slide.
    private var swapTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .materialize(anchor: .top, blur: 10, scale: 0.92)
    }

    /// In-panel slide changes (carousel). Top-anchored, no horizontal offset.
    private var slideTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .materialize(anchor: .top, blur: 6, scale: 0.96)
    }

    // Shadow tokens. Under reduced transparency we drop the offset/depth
    // gradient since the glass fill has been replaced with a solid.
    private var shadowColor: Color {
        if vm.presentation == .expanded { return .black.opacity(0.55) }
        if isHovering { return .black.opacity(0.30) }
        return .clear
    }
    private var shadowRadius: CGFloat { vm.presentation == .expanded ? 18 : 6 }
    private var shadowY:      CGFloat { vm.presentation == .expanded ?  8 : 2 }

    // MARK: - Chrome
    //
    // BOTH PATHS — one surface, morphing geometry
    // -------------------------------------------
    // Glass and classic are the same mechanism with a different fill: a
    // SINGLE surface whose frame (`vm.size`) and NotchShape radii are driven
    // by `presentation` and interpolated by the presentation spring. The
    // spring drives real geometry, so the morph is interruptible at any
    // point — the animation retargets from its live value because it IS the
    // value, not a view swap (apple-design §3).
    //
    // An earlier glass path swapped two fixed-size views with matched
    // `glassEffectID`s instead. The glass morphed, but the content was
    // inserted with the DEFAULT transition — an opacity fade, at final size,
    // unanchored — so the open read as "blob stretches + picture fades in",
    // not one material carrying its content out of the notch. Lesson, for
    // whoever touches this next: `glassEffectID` morphs the glass, and ONLY
    // the glass. Content needs its own top-anchored materialize transition
    // (`swapTransition`) either way; what it must never get is a horizontal
    // offset — that is what read as a slide.
    //
    // Both paths are top-centered in the window so a width change (185 →
    // 520) grows equally left and right of the physical notch, and height
    // grows downward from the screen edge.

    @available(macOS 26.0, *)
    @ViewBuilder
    private var liquidGlassIsland: some View {
        let shape = NotchShape(topRadius: vm.topRadius, bottomRadius: vm.bottomRadius)
        islandContent
            .frame(width: vm.size.width, height: vm.size.height)
            .clipShape(shape)
            // Opaque underlay only while collapsed — glass alone still
            // samples bright desktop and washes the pill to light grey.
            .background {
                if vm.presentation == .collapsed {
                    shape.fill(Color.black)
                }
            }
            .modifier(IslandGlassStyle(
                shape: shape,
                presentation: vm.presentation,
                slideIndex: vm.slideIndex
            ))
            .frame(maxWidth: .infinity, alignment: .top)
    }

    /// Pre-Liquid-Glass / reduce-transparency fallback: same morphing
    /// surface, solid fill.
    @ViewBuilder
    private var classicChrome: some View {
        let shape = NotchShape(topRadius: vm.topRadius, bottomRadius: vm.bottomRadius)
        islandContent
            .frame(width: vm.size.width, height: vm.size.height)
            .background(Color.black)
            .clipShape(shape)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.black)
                    .frame(height: 1)
                    .padding(.horizontal, vm.topRadius)
            }
            .frame(maxWidth: .infinity, alignment: .top)
    }

    /// Live pull feedback, anchored to the top edge. Rubber-banded per
    /// apple-design §9 — eager at first, progressively more resistance the
    /// further past the commit point the pull goes — and sized to be felt:
    /// the pull that commits (28pt) reads as ~4.5% stretch, where the old
    /// linear 0.15%/pt barely registered before the state flipped.
    private var gestureScale: CGFloat {
        let dy = vm.gestureProgress
        guard dy != 0 else { return 1 }
        return 1 + Self.rubberband(dy, dimension: 120) / 300
    }

    /// Apple's rubber-band curve (apple-design §9): give approaches
    /// `dimension` asymptotically as the pull grows, so the stretch is
    /// naturally bounded instead of clamped.
    private static func rubberband(
        _ overshoot: CGFloat, dimension: CGFloat, constant: CGFloat = 0.55
    ) -> CGFloat {
        (overshoot * dimension * constant) / (dimension + constant * abs(overshoot))
    }

    // MARK: - Routing
    //
    // Two orthogonal switches, in this order:
    //
    //   presentation × phase   — collapsed pill vs expanded canvas,
    //                            dormant vs live. Structural.
    //   slideIndex             — which project is on stage while expanded.
    //                            Content-only. Slide 0 is F1. Grass is
    //                            parked (see slideCount).
    //
    // Collapsed content is always the F1 project — the collapsed pill is the
    // one thing on screen most of the time and belongs to whatever is being
    // watched by the app, not to a carousel.

    /// Content routing for the single morphing surface — both chromes.
    /// Each case materializes in/out (top-anchored) while the surface
    /// geometry morphs underneath it.
    @ViewBuilder
    private var islandContent: some View {
        switch (vm.presentation, vm.phase) {
        case (.collapsed, .dormant), (.collapsed, .loading):
            NotchPill(
                trailing: data.race.raceStartUtc.map { .countdown($0) }
                    ?? .idle(data.race.countryCode),
                earWidth: NotchMetrics.liveEarWidth,
                notchWidth: vm.physicalNotchSize.width,
                height: vm.physicalNotchSize.height
            )
            .transition(swapTransition)

        case (.collapsed, .live(let session)):
            NotchPill(
                trailing: session.order.first.map {
                    .leader(position: $0.position, code: $0.code, teamColor: $0.teamColor)
                } ?? .idle(session.phaseLabel),
                earWidth: NotchMetrics.liveEarWidth,
                notchWidth: vm.physicalNotchSize.width,
                height: vm.physicalNotchSize.height
            )
            .transition(swapTransition)

        case (.collapsed, .result(let result)):
            NotchPill(
                trailing: result.entries.first.map {
                    .leader(position: $0.position, code: $0.code, teamColor: $0.teamColor)
                } ?? .idle(result.title),
                earWidth: NotchMetrics.liveEarWidth,
                notchWidth: vm.physicalNotchSize.width,
                height: vm.physicalNotchSize.height
            )
            .transition(swapTransition)

        case (.expanded, _):
            expandedSlide
                .transition(swapTransition)
        }
    }

    /// The slide dispatch. Keyed with `.id(vm.slideIndex)` so SwiftUI performs
    /// a real transition between hierarchies rather than trying to interpolate
    /// two structurally different views into each other.
    @ViewBuilder
    private var expandedSlide: some View {
        Group {
            switch vm.slideIndex {
            case 0:
                f1Slide
            // Grass parked — restore with `slideCount = 2` and:
            // case 1: GrassSlide(playing: vm.presentation == .expanded)
            default:
                EmptyView()
            }
        }
        .id(vm.slideIndex)
        // Slide swaps materialize from the centre (no horizontal offset) —
        // see `slideTransition`. The materialize itself signals the change.
        .transition(slideTransition)
    }

    /// Slide 0. The F1 project itself routes on phase — dormant is the race
    /// panel, live is the qualifying panel — because they share the same
    /// domain, not because they share a slide index.
    ///
    /// Both the horizontal/bottom padding AND the top spacer that clears the
    /// physical notch live on the slide, not on the shared chrome. Slides
    /// that want to bleed all four edges (the grass field) just don't apply
    /// any of them.
    @ViewBuilder
    private var f1Slide: some View {
        VStack(spacing: 0) {
            // Notch clearance, plus a little so the first row of content is
            // not sitting directly against the hardware cutout.
            //
            // The terminal screen does NOT take it: its status band is
            // designed to sit *beside* the cutout in the ears, and a spacer
            // here would push it down by the height of the notch and cost the
            // panel its last row. It carries its own insets in
            // `TerminalLayout` instead.
            if !usesFullBleed {
                Spacer(minLength: vm.physicalNotchSize.height + PanelLayout.topClearance)
            }
            Group {
                if showsSignIn {
                    OpenF1SignInPanel()
                } else if vm.showsLoadingIntro || vm.phase == .loading {
                    LoadingPanel()
                } else {
                    switch vm.phase {
                    case .live(let session):
                        LiveQualifyingPanel(
                            state: session,
                            tableView: vm.tableView,
                            raceStart: data.race.raceStartUtc,
                            round: data.race.round,
                            animating: true,
                            onListHover: vm.setBrowsingList
                        )
                    case .result(let result):
                        SessionResultPanel(
                            state: result,
                            tableView: vm.tableView,
                            raceStart: data.race.raceStartUtc,
                            round: data.race.round,
                            animating: true,
                            onListHover: vm.setBrowsingList
                        )
                    case .loading:
                        LoadingPanel()
                    case .dormant:
                        RacePanel(data: data, animating: true)
                    }
                }
            }
            .id(vm.showsLoadingIntro)
            .transition(swapTransition)
            .padding(.horizontal, fullBleedOrSignIn ? 0 : PanelLayout.horizontalPadding)
            .padding(.bottom, fullBleedOrSignIn ? 0 : PanelLayout.bottomPadding)
            .padding(.horizontal, showsSignIn ? 8 : 0)
            .padding(.bottom, showsSignIn ? 18 : 0)
        }
    }

    /// Terminal grid and loading art both bleed to the island edge.
    private var usesFullBleed: Bool {
        if showsSignIn { return false }
        if vm.showsLoadingIntro { return true }
        switch vm.phase {
        case .live, .result, .loading: return true
        case .dormant:                 return false
        }
    }

    private var fullBleedOrSignIn: Bool { usesFullBleed || showsSignIn }

    /// Unsigned-in first expand: the island itself is the sign-in surface.
    private var showsSignIn: Bool {
        !auth.isSignedIn
    }

    // MARK: - Tap
    //
    // Two responsibilities, split on presentation:
    //
    //   expanded  — cycle the F1 demo pages (dormant race panel → Q1 → … →
    //               Q3 → dormant). That is the in-island pagination. Project
    //               slides (grass, etc.) stay parked at slideCount = 1.
    //   collapsed — DEBUG still uses the same cycler so a closed pill can
    //               preview live ears; release toggles open/close.

    private func handleTap() {
        if showsSignIn { return }

        #if DEBUG
        // Option-click, not plain click. The synthetic states carry invented
        // lap times, and wiring them to the primary tap meant every ordinary
        // interaction with the island replaced real feed data with fiction —
        // indistinguishable from the feed being broken. Demo state is also
        // still in the menu bar, which is the discoverable way in.
        if NSEvent.modifierFlags.contains(.option) {
            vm.cycleDemoState()
            return
        }
        #endif

        if vm.presentation == .expanded {
            // The live SessionFeed owns phase, so a tap cannot change what the
            // session is doing — but it can change which half of it you are
            // looking at. No-op outside Q1/Q2, where there is no drop zone.
            vm.advanceTableView()
        } else {
            vm.toggle()
        }
    }

    // MARK: - Hover
    //
    // Both directions are debounced. Undebounced hover on a strip that sits
    // under the menu bar produces constant spurious open/close cycles.

    private func handleHover(_ hovering: Bool) {
        hoverTask?.cancel()

        withAnimation(NotchViewModel.interactiveAnimation) {
            isHovering = hovering
        }

        // Open-hand cursor for the whole island surface (collapsed + expanded).
        IslandCursor.apply(hovering: hovering)

        hoverTask = Task {
            try? await Task.sleep(for: hovering ? hoverOpenDelay : hoverCloseDelay)
            guard !Task.isCancelled else { return }

            if hovering {
                vm.expand()
                if showsSignIn { AppDelegate.current?.focusNotch() }
            } else if !showsSignIn {
                vm.collapse()
            }
            if !showsSignIn { AppDelegate.current?.releaseNotchFocus() }
        }
    }

    // MARK: - Pull gesture
    //
    // Two ways to commit, per apple-design §5–6:
    //
    //   distance — pull past 28pt and it opens under the finger, mid-drag.
    //   momentum — at release, the velocity is projected forward; a short
    //              flick that never crossed 28pt still commits if it *would
    //              have* coasted past it.
    //
    // Either way the release velocity is handed to the spring, so the
    // animation continues at the finger's exact speed instead of restarting
    // from zero — that seam is the difference between "fluid" and "fine".

    private static let pullCommitDistance: CGFloat = 28

    /// Apple's momentum projection: where the gesture would coast to.
    /// 0.99 is the "snappier" deceleration rate — right for a short pull,
    /// where the scroll-like 0.998 would commit on almost any touch.
    private static func project(
        _ velocity: CGFloat, decelerationRate: CGFloat = 0.99
    ) -> CGFloat {
        (velocity / 1000) * decelerationRate / (1 - decelerationRate)
    }

    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let dy = value.translation.height

                switch vm.presentation {
                case .collapsed where dy > 0:
                    vm.gestureProgress = dy
                    if dy > Self.pullCommitDistance {
                        vm.expand(velocity: value.velocity.height)
                    }
                case .expanded where dy < 0:
                    vm.gestureProgress = dy
                    if dy < -Self.pullCommitDistance {
                        vm.collapse(velocity: value.velocity.height)
                    }
                default:
                    break
                }
            }
            .onEnded { value in
                let projected = value.translation.height + Self.project(value.velocity.height)

                switch vm.presentation {
                case .collapsed where projected > Self.pullCommitDistance:
                    vm.expand(velocity: value.velocity.height)
                case .expanded where projected < -Self.pullCommitDistance:
                    vm.collapse(velocity: value.velocity.height)
                default:
                    break
                }

                withAnimation(NotchViewModel.interactiveAnimation) {
                    vm.gestureProgress = 0
                }
            }
    }
}

/// Tap + pull are disabled while the sign-in form is up so fields and the
/// Sign in button actually receive clicks.
///
/// Gated with `GestureMask` rather than an `if`. Branching the body between
/// `content.gesture(...)` and a bare `content` gives SwiftUI two different
/// view trees, so every flip tears the island down and rebuilds it — which
/// reset the table's entrance state, re-fired `onHover`, and flipped the flag
/// straight back. The result was a rebuild loop that left the panel blank.
/// `including:` changes a value, not the structure.
private struct IslandInputGestures<Pull: Gesture>: ViewModifier {
    let enabled: Bool
    let onTap: () -> Void
    let pull: Pull

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(TapGesture().onEnded(onTap), including: mask)
            .gesture(pull, including: enabled ? .subviews : .none)
    }

    private var mask: GestureMask { enabled ? .all : .none }
}

// MARK: - Liquid Glass style
//
// Glass variants come from Apple's Liquid Glass API — there is no public
// blur-radius knob; blur strength is owned by the system material.
//
//   Docs: https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)
//         https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views
//   WWDC: Meet Liquid Glass (WWDC25-219) — `.regular` vs `.clear`
//
// From WWDC25-219, `.clear` is for when ALL three hold:
//   1. Over media-rich content (here: the desktop wallpaper behind the panel)
//   2. Content is not hurt by a dimming layer
//   3. Foreground content is bold/bright (F1 uses light type on glass)
// Untinted `.regular` in this floating NSPanel read as an opaque milk slab
// with no glass sense — `.clear` + the documented dimming layer is the
// official path to higher translucency.

/// Applies the documented glass variant per island state.
@available(macOS 26.0, *)
private struct IslandGlassStyle: ViewModifier {
    let shape: NotchShape
    let presentation: NotchPresentation
    let slideIndex: Int

    /// Fill under the expanded F1 panel.
    ///
    /// Opaque. The Figma frames draw the screen as a solid near-black bezel
    /// (`#040508`), and every attempt to let the desktop through cost more
    /// than it returned:
    ///
    ///     0.82 black   near-opaque anyway, and it flattened the chips
    ///     0.75 black   the WCAG floor, still reading grey rather than black
    ///     0.35 tint    visibly transparent and far too light
    ///
    /// So the panel is the screen colour at full strength. The glass layer is
    /// kept under it for its edge treatment — the specular rim that makes the
    /// shape read as a physical object — but it no longer samples the
    /// wallpaper through the face.
    ///
    /// The collapsed pill is unaffected and still uses tinted `.regular`.
    private static let expandedFill = F1Theme.Terminal.screen

    func body(content: Content) -> some View {
        switch (presentation, slideIndex) {
        case (.expanded, 0):
            // F1 — solid screen colour. See `expandedFill`.
            content
                .background(shape.fill(Self.expandedFill))
                .glassEffect(.clear, in: shape)
        case (.expanded, _):
            // Reserved for grass / future slides — darker regular tint.
            content.glassEffect(.regular.tint(Color.black.opacity(0.72)), in: shape)
        case (.collapsed, _):
            content.glassEffect(.regular.tint(Color.black.opacity(0.92)), in: shape)
        }
    }
}

// MARK: - Previews
//
// The four routed states. Live ones use SYNTHETIC data — see
// QualifyingPreviewData.swift.

@MainActor
private func previewNotch(
    expanded: Bool,
    phase: NotchPhase = .dormant
) -> some View {
    let vm = NotchViewModel()
    vm.apply(phase)
    if expanded { vm.expand() }

    return NotchContentView(data: .load())
        .environmentObject(vm)
        .frame(width: NotchMetrics.windowSize.width, height: NotchMetrics.windowSize.height)
        .background(Color.gray.opacity(0.35))
}

#Preview("Collapsed · dormant") {
    previewNotch(expanded: false)
}

#Preview("Collapsed · live Q1") {
    previewNotch(expanded: false, phase: .live(.previewQ1Closing))
}

#Preview("Expanded · dormant") {
    previewNotch(expanded: true)
}

#Preview("Expanded · live Q1") {
    previewNotch(expanded: true, phase: .live(.previewQ1Closing))
}

#Preview("Expanded · live Q3") {
    previewNotch(expanded: true, phase: .live(.previewQ3))
}
