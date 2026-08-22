# island-f1 — working notes for agents

macOS notch overlay (Dynamic-Island-style). Architecture and setup live in
README.md; this file holds the rules that aren't obvious from the code and
that past sessions got wrong.

## Motion rules

The craft bar is `.agents/skills/apple-design` (principles) and
`.agents/skills/review-animations` (review rules + STANDARDS.md values).
Read them before touching any animation.

1. **One morphing surface, never a view swap.** The open/close animation is
   a single surface whose frame (`vm.size`) and `NotchShape` radii are
   interpolated by the presentation spring — on BOTH the Liquid Glass and
   classic paths. Do not reintroduce the two-fixed-frame `glassEffectID`
   swap: `glassEffectID`/`.matchedGeometry` morphs the glass and ONLY the
   glass; the content gets the default opacity fade at final size, which
   reads as a crossfade, not a morph.

2. **Content materializes; it never bare-fades.** State swaps inside the
   surface use `.materialize(anchor: .top, …)` (blur + scale + opacity
   together, MaterializeTransition.swift). No horizontal offsets — offsets
   read as a slide. Reduced motion swaps materialize for plain `.opacity`.

3. **The view model owns presentation/phase animations.** All mutations go
   through `vm.expand/collapse/apply/advanceSlide`, each wrapped in
   `withAnimation` chosen by the VM. Views must NOT add
   `.animation(value:)` for `presentation`, `phase`, or `slideIndex` — a
   view-side driver silently overrides the VM transaction, which is how the
   reduced-motion branch was dead and gesture velocity got dropped. The one
   allowed view-side animation is the interactive spring on
   `gestureProgress` (live input smoothing).

4. **Gestures hand their velocity to the spring.** `expand(velocity:)` /
   `collapse(velocity:)` take the drag's release velocity (pt/s) and feed
   it to `interpolatingSpring(initialVelocity:)`, normalised by the height
   travel. Release decisions use momentum projection (`project()` in
   NotchContentView), not raw distance alone.

5. **Motion tokens live in two places only:** spring/curve definitions in
   `NotchViewModel` (+ `F1Theme` for shared curves), view-side
   transition/feedback tokens in the "Motion tokens" section of
   `NotchContentView`. A feel change is a token change, not a hunt.

6. **Reduced motion / reduced transparency** are handled in three spots:
   `vm.reduceMotion` (kept current by the view, collapses springs to a
   0.2s ease), the transition tokens (materialize → opacity), and the
   chrome branch (glass → solid). Keep all three when adding states.

## Build

`xcodegen` regenerates IslandF1.xcodeproj from project.yml. Deployment
target macOS 14; the Liquid Glass path is `#available(macOS 26.0, *)`.
Verify with:

```bash
xcodebuild -project IslandF1.xcodeproj -scheme IslandF1 -configuration Debug -derivedDataPath build build
```

**`-derivedDataPath build` is not optional.** The app that actually gets
launched lives at `build/Build/Products/Debug/IslandF1.app`. Without the flag
xcodebuild writes to `~/Library/Developer/Xcode/DerivedData/IslandF1-<hash>/`
instead, which nothing launches — so the build succeeds, every check passes,
and the running app is still the old one. That failure is silent and costs a
whole session before anyone notices the UI never changed.

After adding or removing a file in `Sources/` or `Resources/`, run `xcodegen`
first: the project lists files individually, so a new file compiles into
nothing until the project is regenerated.
