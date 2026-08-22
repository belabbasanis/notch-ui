# 005 — Orchestrate the grid's entrance instead of arriving as one block

- **Status**: DONE
- **Commit**: cc6532d
- **Severity**: LOW
- **Category**: Cohesion & tokens / Missed opportunities
- **Estimated scope**: 1 file, ~35 lines

## Problem

The whole island content — header, three dotted rules, seven header chips,
forty-nine data cells and the footer — materializes as a single block:

```swift
// Sources/NotchContentView.swift:104-107 — current
private var swapTransition: AnyTransition {
    if reduceMotion { return .opacity }
    return .materialize(anchor: .top, blur: 10, scale: 0.92)
}
```

Kowalski's **orchestration** is *"deliberately timing multiple animations so
they feel like one coordinated motion"*, and his **stagger** entry prescribes
30–80ms between items. This repo already has the token —
`F1Theme.rowStagger = 0.045` at `Sources/F1Theme.swift:76` — and currently
uses it in exactly one place, where it does nothing (see **Related** below).

## The constraint that shapes this plan

The island opens on **hover**, which puts it in the "tens of times a day" tier
of Kowalski's frequency table: *"remove or drastically reduce."* A 7 × 45ms
stagger is a 315ms tail on something the user triggers by accident all day.

So this plan deliberately uses the **bottom** of his band, not the middle:
**30ms**, for a 210ms tail, finishing inside the 0.42s open spring. Stagger is
decorative and must never gate interaction — the rows are hit-testable and
readable from frame one regardless of opacity.

If the feel check says even 30ms is too much, the fallback is in
**Optional narrowing** below. Do not skip straight to it.

## Target

Rows fade and rise into place top-down, 30ms apart, on the existing `swap`
curve — `cubic-bezier(0.23, 1, 0.32, 1)` at 240ms, which is already
Kowalski's prescribed strong ease-out and already the repo's token.

| Property | Value |
| --- | --- |
| Per-row delay | `0.030s` |
| Offset | `y: 6` → `0` |
| Opacity | `0` → `1` |
| Curve | `F1Theme.swap` (`Sources/F1Theme.swift:69`) |
| Reduced motion | No stagger, no offset — all rows at full opacity immediately |

```swift
// target — Sources/F1Theme.swift, beside `rowStagger`

/// Stagger for the terminal grid specifically. 30ms, the bottom of the
/// 30-80ms band, because the island opens on hover — Kowalski's frequency
/// table puts that in the "drastically reduce" tier, and seven rows at the
/// 45ms `rowStagger` would be a 315ms tail on an accidental trigger.
static let gridStagger: TimeInterval = 0.030
```

## Repo conventions to follow

- Curve and timing tokens live in `F1Theme` (`CLAUDE.md` "Motion rules" §5).
- `CLAUDE.md` "Motion rules" §3 forbids view-side `.animation(_:value:)` for
  `presentation`, `phase` or `slideIndex`. The `revealed` flag introduced
  below is **local `@State` owned by the view**, not one of those three, so
  driving it from the view is correct and is the only way to get a per-index
  delay in SwiftUI.
- Exemplar of reduced-motion branching on a view token:
  `Sources/TerminalPanel.swift:443`.

## Steps

1. Add `gridStagger` to `Sources/F1Theme.swift` beside `rowStagger` (line 76),
   exactly as written under **Target**.

2. In `Sources/TerminalPanel.swift`, add to `TerminalPanel`:

   ```swift
   /// Drives the entrance stagger. Flipped once, on appear, so each row can
   /// carry its own delay — a `.transition` cannot express per-index timing.
   @State private var revealed = false
   ```

3. Rewrite the `ForEach` body in `standings` (`Sources/TerminalPanel.swift:417`)
   to carry an index and stagger off it:

   ```swift
   ForEach(Array(paddedRows.enumerated()), id: \.element.id) { index, row in
       TerminalGridRow(cells: row.cells)
           .frame(height: TerminalLayout.rowHeight, alignment: .center)
           .opacity(revealed ? 1 : 0)
           .offset(y: revealed || reduceMotion ? 0 : 6)
           .animation(
               reduceMotion
                   ? .easeOut(duration: 0.2)
                   : F1Theme.swap.delay(Double(index) * F1Theme.gridStagger),
               value: revealed
           )
   }
   ```

4. Set the flag when the panel appears, and reset it when it goes away so a
   reopen re-runs the entrance:

   ```swift
   .onAppear { revealed = true }
   .onDisappear { revealed = false }
   ```

   Put both on the `standings` `VStack`, after `.padding(.top:)`.

5. Do NOT stagger the header chips, the rules or the footer in this pass. The
   rows carry the orchestration; adding three more staggered groups on a
   hover-triggered surface is exactly the over-animation the frequency table
   warns about.

## Boundaries

- Do NOT change `swapTransition` or `slideTransition` in
  `Sources/NotchContentView.swift` — the surface morph is settled and
  `CLAUDE.md` "Motion rules" §1 documents why.
- Do NOT change `rowTransition` (`Sources/TerminalPanel.swift:443`).
- Do NOT change `F1Theme.rowStagger` (line 76) — `RacePanel` reads it.
- Do NOT stagger anything that is not a standings row.
- Do NOT let the stagger gate interaction: rows must remain hit-testable and
  the tap-to-swap gesture must work during the entrance.
- Do NOT add dependencies.
- If the code at the cited lines does not match, STOP and report.

## Optional narrowing (only if the feel check fails)

If a 210ms tail still feels like a delay on repeated hover-opens, gate the
stagger to the **first** open per phase: hold a `hasRevealedOnce` flag keyed on
the segment label, and skip the delay (pass `F1Theme.swap` with no `.delay`)
on subsequent opens. This mirrors Kowalski's tooltip rule — the first one
animates, the rest are instant. Do not implement this pre-emptively.

## Related, NOT in scope

`Sources/RacePanel.swift:93-96` has a stagger that never fires:
`.animation(F1Theme.spring.delay(...), value: animating)` where `animating` is
the literal `true` passed at `Sources/NotchContentView.swift:311`, so the value
never changes and the modifier never triggers. It is a separate finding for a
separate plan. Do not fix it here — but do not copy its pattern either; step 3
above uses a flag that actually changes, which is the difference.

## Verification

- **Mechanical**:
  ```bash
  xcodegen && xcodebuild -project IslandF1.xcodeproj -scheme IslandF1 -configuration Debug -derivedDataPath build build
  ```
  Expect `** BUILD SUCCEEDED **`.
- **Feel check**: hover the notch to open it, ten times in a row, at natural
  speed. Confirm:
  - Rows arrive top-down as one coordinated sweep, not as seven separate
    events. If you can count them, the delay is too long.
  - By the tenth open it has not become annoying. This is the check that
    matters most — if it has, apply **Optional narrowing**.
  - Opening and closing rapidly never leaves a row stuck at partial opacity.
  - Tapping the panel during the entrance still swaps standings ↔ eliminations.
  - The header, rules and footer still arrive with the surface, unstaggered.
  - With Reduce motion on, all rows appear together with no offset.
- **Done when**: the entrance reads as the screen populating rather than as a
  list animating in, and ten consecutive hover-opens do not irritate.
