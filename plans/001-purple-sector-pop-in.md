# 001 — Make a session-best sector "pop in" from its own cell

- **Status**: DONE
- **Commit**: cc6532d
- **Severity**: MEDIUM
- **Category**: Missed opportunities / Physicality & origin
- **Estimated scope**: 2 files, ~40 lines

## Problem

A driver taking the fastest sector of the session is the highest-emotion event
on a timing screen. Right now it gets SwiftUI's default crossfade, inherited
from whatever transaction the feed's phase update opened — a 0.5s spring with
bounce 0.22. There is no emphasis at all: the cell simply becomes a chip.

The cell is built here — the `.text` case becomes the `.chip` case when the
driver's sector matches the session best:

```swift
// Sources/TerminalPanel.swift:488 — current
let sectorCells: [TerminalCell] = (0..<3).map { index in
    let value = entry.sectorText(index)
    guard
        let own = entry.sectors.indices.contains(index) ? entry.sectors[index] : nil,
        let best = bestSectors.indices.contains(index) ? bestSectors[index] : nil,
        abs(own - best) < 0.0005
    else {
        return .text(value, F1Theme.Terminal.muted)
    }
    return .chip(value, F1Theme.Terminal.best)
}
```

And rendered here. Note the two `switch` branches build **separate `Text`
views**, so when a cell flips from `.text` to `.chip` SwiftUI destroys one
`Text` and inserts another — the number itself crossfades even though its
string is usually identical:

```swift
// Sources/TerminalPanel.swift:76-95 — current
switch cell {
case .text(let value, let color):
    Text(value)
        .font(F1Theme.Terminal.mono(TerminalLayout.rowSize, .medium))
        .foregroundStyle(color)
        .lineLimit(1)
        .frame(width: width, alignment: .leading)

case .chip(let value, let fill):
    Text(value)
        .font(F1Theme.Terminal.mono(TerminalLayout.rowSize, .bold))
        .foregroundStyle(F1Theme.Terminal.screen)
        .lineLimit(1)
        .padding(.horizontal, TerminalLayout.chipPaddingH)
        .padding(.vertical, TerminalLayout.chipPaddingV)
        .frame(width: width, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: TerminalLayout.chipRadius, style: .continuous)
                .fill(fill)
        )
```

## Target

Emil Kowalski's "pop in" (element appears with a slight overshoot) combined
with his origin-aware rule (scale from the trigger, not the centre). The chip's
trigger is the cell it occupies, so it grows from `.leading`.

Exact values, from `.agents/skills/improve-animations/AUDIT.md` and
https://emilkowal.ski/ui/7-practical-animation-tips:

- Initial scale **0.93** (his stated example value; never `scale(0)`)
- Anchor **`.leading`**
- Overshoot via spring **bounce 0.3** — the top of the 0.1–0.3 band. He
  reserves bounce for "playful interactions" and rare moments; a session-best
  is rare (a handful per session), so bounce is earned here and nowhere else
  on this screen.
- Duration **0.2s** — inside the "UI stays under 300ms" rule.

The number must NOT re-enter. Only the chip's background arrives.

```swift
// target — Sources/F1Theme.swift, inside `extension F1Theme { enum Terminal { … } }`

/// A chip arriving on a cell that previously held plain text: a
/// session-best sector, or POLE changing hands. The one place on this
/// screen where visible bounce is earned — it is a rare, high-emotion
/// event, which is the only case Kowalski's frequency table allows
/// delight for.
static let chipArrival = Animation.spring(duration: 0.2, bounce: 0.3)
```

## Repo conventions to follow

- Motion tokens live in two places only (see `CLAUDE.md` "Motion rules" §5):
  spring/curve definitions in `NotchViewModel` and `F1Theme`, view-side
  transition tokens in the "Motion tokens" section of `NotchContentView`.
  This is a curve, so it goes in `F1Theme.Terminal` next to
  `F1Theme.Terminal.best`.
- Exemplar for a scoped transition on a subview:
  `Sources/TerminalPanel.swift:443` (`rowTransition`).
- Exemplar for reduced-motion branching: `Sources/TerminalPanel.swift:443`
  returns `.opacity` when `reduceMotion` is set.

## Steps

1. In `Sources/F1Theme.swift`, inside the `Terminal` enum, add the
   `chipArrival` token exactly as written under **Target** above.

2. In `Sources/TerminalPanel.swift`, restructure `TerminalCellView`
   (line 70) so a single `Text` is built once and the chip treatment is
   applied conditionally. Replace the whole `switch` in `body` with:

   ```swift
   var body: some View {
       switch cell {
       case .text(let value, let color):
           label(value, weight: .medium, color: color, chip: nil)
       case .chip(let value, let fill):
           label(value, weight: .bold, color: F1Theme.Terminal.screen, chip: fill)
       case .blank:
           Color.clear.frame(width: width, height: 1)
       }
   }

   /// One cell. The `Text` is structurally identical in both branches so
   /// SwiftUI keeps its identity when a plain cell becomes a chip — the
   /// number stays put and only the fill arrives.
   private func label(
       _ value: String,
       weight: Font.Weight,
       color: Color,
       chip: Color?
   ) -> some View {
       Text(value)
           .font(F1Theme.Terminal.mono(TerminalLayout.rowSize, weight))
           .foregroundStyle(color)
           .lineLimit(1)
           .padding(.horizontal, chip == nil ? 0 : TerminalLayout.chipPaddingH)
           .padding(.vertical, chip == nil ? 0 : TerminalLayout.chipPaddingV)
           .frame(width: width, alignment: .leading)
           .background(chipBackground(chip))
   }

   @ViewBuilder
   private func chipBackground(_ fill: Color?) -> some View {
       if let fill {
           RoundedRectangle(cornerRadius: TerminalLayout.chipRadius, style: .continuous)
               .fill(fill)
               .transition(chipTransition)
       }
   }

   /// Kowalski's "pop in", origin-aware: the fill grows from the cell's
   /// own leading edge, never from nothing (0.93, not 0).
   private var chipTransition: AnyTransition {
       reduceMotion
           ? .opacity
           : .scale(scale: 0.93, anchor: .leading).combined(with: .opacity)
   }
   ```

3. Add the reduced-motion environment read to `TerminalCellView`, directly
   under its stored properties:

   ```swift
   @Environment(\.accessibilityReduceMotion) private var reduceMotion
   ```

4. Scope the arrival animation to the background only, so it does not fight
   the view model's phase transaction. Add this modifier to the
   `RoundedRectangle` inside `chipBackground`, after `.transition(...)`:

   ```swift
   .transaction { $0.animation = reduceMotion ? .easeInOut(duration: 0.2) : F1Theme.Terminal.chipArrival }
   ```

5. Build and confirm the panel still renders (see Verification).

## Boundaries

- Do NOT add `.animation(_:value:)` keyed on `vm.phase`, `vm.presentation` or
  `vm.slideIndex` anywhere. `CLAUDE.md` "Motion rules" §3 forbids it: the view
  model owns those transactions, and a second driver silently overrides it.
  The `.transaction` in step 4 is scoped to one shape and is not a driver for
  those values.
- Do NOT change `F1Theme.spring`, `NotchViewModel.phaseAnimation`, or any
  open/close spring.
- Do NOT change `TerminalLayout` values, column widths, or any colour.
- Do NOT change which cells become chips — the `abs(own - best) < 0.0005`
  rule at `Sources/TerminalPanel.swift:488` stays exactly as is.
- Do NOT add dependencies.
- If the code at the cited lines does not match, STOP and report.

## Optional refinement (only if the feel check says the pop is too quiet)

Flash the fill white before settling to `#b799ff`. Overlay a white
`RoundedRectangle` on the chip that fades 1 → 0 over 0.2s with the same
`chipArrival` curve. Do not implement this in the first pass — judge the pop
alone first.

## Verification

- **Mechanical**:
  ```bash
  xcodegen && xcodebuild -project IslandF1.xcodeproj -scheme IslandF1 -configuration Debug -derivedDataPath build build
  ```
  Expect `** BUILD SUCCEEDED **` and no new warnings.
- **Feel check**: launch `build/Build/Products/Debug/IslandF1.app`, open the
  island, and use the DEBUG demo cycler (option-click the island, see
  `Sources/NotchContentView.swift` `handleTap`) to step between synthetic
  states so chips appear and disappear. Confirm:
  - The purple fill grows from the **left edge** of its cell, not from the
    centre and not from the middle of the row.
  - The **number does not fade or move** when the chip arrives — only the
    fill animates.
  - There is a visible overshoot: the fill briefly exceeds its final size.
  - Nothing else on the panel changed timing — the open/close morph, the 6s
    table rotation and the row reorder all feel exactly as before.
  - With `reduceMotion` on (System Settings › Accessibility › Display ›
    Reduce motion), the chip fades in with no scale, and the number still
    does not move.
- **Done when**: a sector cell flipping to purple reads as a stamp landing on
  the cell rather than a crossfade, and the three checks above hold.
