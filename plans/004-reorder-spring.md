# 004 — Take the bounce out of table reordering

- **Status**: DONE
- **Commit**: cc6532d
- **Severity**: MEDIUM
- **Category**: Cohesion & tokens / Interruptibility
- **Estimated scope**: 2 files, ~20 lines

## Problem

When a driver improves and rows swap position, the movement inherits the view
model's phase transaction:

```swift
// Sources/NotchViewModel.swift:134 — current
static let phaseAnimation = F1Theme.spring
```

```swift
// Sources/F1Theme.swift:64 — current
static let spring = Animation.spring(duration: 0.5, bounce: 0.22)
```

Kowalski's rule on bounce is explicit: keep it in the 0.1–0.3 band, but
*"avoid bounce in most UI — reserve for drag-to-dismiss and playful
interactions."* A live timing sheet is neither. 0.22 is numerically legal and
wrong in intent: seven rows of data overshooting their positions reads as
playful on a surface whose entire personality is "instrument".

This is also a case the token's own documentation did not anticipate.
`phaseAnimation` is commented as *"the notch is reacting to the world, not
responding to a press"* — written when a phase change meant the collapsed pill
changing width. Row reordering inside a seven-row grid did not exist then.

## Target

A dedicated reorder curve, scoped to the standings list only. Same 0.5s
perceptual duration so it stays in family with the rest of the panel, with the
bounce taken down to the bottom of the band.

```swift
// target — Sources/NotchViewModel.swift, beside the other springs

/// Rows changing position in the timing grid.
///
/// Bounce 0.1, not `F1Theme.spring`'s 0.22: bounce is reserved for
/// drag-to-dismiss and playful interactions, and a timing sheet is neither.
/// Seven rows overshooting their slots reads as toy-like on a surface whose
/// whole personality is "instrument". Scoped to the grid rather than applied
/// to `phaseAnimation`, because the collapsed pill widening when a session
/// starts IS the notch reacting to the world and should keep its character.
static let reorderAnimation = Animation.spring(duration: 0.5, bounce: 0.1)
```

## Repo conventions to follow

- Spring definitions live in `NotchViewModel` (`CLAUDE.md` "Motion rules" §5),
  next to `openAnimation` / `closeAnimation` / `phaseAnimation`
  (`Sources/NotchViewModel.swift:122-137`).
- Exemplar of reduced-motion branching on a VM spring:
  `Sources/NotchViewModel.swift:247` — `reduceMotion ? Self.reducedMotionAnimation : Self.phaseAnimation`.
- The standings list is `Sources/TerminalPanel.swift:417`.

## Steps

1. Add `reorderAnimation` to `NotchViewModel` in `Sources/NotchViewModel.swift`,
   directly after `static let phaseAnimation` (line 134), exactly as written
   under **Target**.

2. In `Sources/TerminalPanel.swift:417`, scope the reorder curve to the
   standings `VStack`. Add this modifier after `.padding(.top, TerminalLayout.listTopPadding)`
   and BEFORE `.id(tableID)`:

   ```swift
   // Rows moving between positions get their own, calmer spring — the
   // ambient phase transaction is tuned for the pill widening, not for a
   // data grid. Scoped with `.transaction` rather than `.animation(value:)`
   // so it overrides the curve without becoming a second driver for
   // `phase` (CLAUDE.md "Motion rules" §3).
   .transaction { transaction in
       guard transaction.animation != nil else { return }
       transaction.animation = reduceMotion
           ? NotchViewModel.reducedMotionAnimation
           : NotchViewModel.reorderAnimation
   }
   ```

3. Confirm `TerminalPanel` already has
   `@Environment(\.accessibilityReduceMotion) private var reduceMotion` in
   scope; it does at the time of writing.

4. Verify the ordering of modifiers on `standings` ends up as:
   `.padding(.top:)` → `.transaction { }` → `.id(tableID)` → `.transition(rowTransition)`.
   The `.transaction` must sit inside `.id`/`.transition` so it colours the
   row movement but does not hijack the standings↔eliminations swap, which is
   owned by `NotchViewModel.advanceTableView()`.

## Boundaries

- Do NOT change `F1Theme.spring` (line 64) — it is shared with the dormant
  race panel and the phase transaction.
- Do NOT change `NotchViewModel.phaseAnimation`, `openAnimation`,
  `closeAnimation` or `interactiveAnimation`.
- Do NOT change `rowTransition` (`Sources/TerminalPanel.swift:443`) — the
  standings↔eliminations blur is plan 005's business, not this one.
- Do NOT add `.animation(_:value:)` keyed on `vm.phase`.
- Do NOT add dependencies.
- If the code at the cited lines does not match, STOP and report.

## Deliberately NOT in scope: the "row gained" tint

The audit also proposed marking a row that moves **up** with a brief tint
sweep (`#b799ff` at 0.10 fading to 0 over 320ms). It is not in this plan
because nothing in the app currently retains a driver's previous position:
`SessionState.order` is rebuilt from scratch on every poll
(`Sources/OpenF1.swift`, `order(at:in:)`), and `TerminalRowModel` carries no
history. Implementing it means threading previous-position state through the
feed or diffing successive `SessionState`s in the view model — real plumbing,
and a separate plan. Do not attempt it here.

## Verification

- **Mechanical**:
  ```bash
  xcodegen && xcodebuild -project IslandF1.xcodeproj -scheme IslandF1 -configuration Debug -derivedDataPath build build
  ```
  Expect `** BUILD SUCCEEDED **`.
- **Feel check**: run the bundled replay through a busy phase — `ReplayFeed`
  cued to mid-Q1 via the debug menu (`Sources/NotchMenu.swift`) — with the
  island open, and watch rows swap. Confirm:
  - Rows **settle** into their new slot rather than overshooting and coming
    back. Watch a single row's position number; it should not pass its target.
  - Movement still feels connected, not linear or robotic — 0.1 is less
    bounce, not zero spring.
  - The collapsed pill widening when a session starts is **unchanged** — it
    should still have its original character. Compare before/after by
    toggling a live demo state with the island closed.
  - The 6s standings↔eliminations swap is unchanged.
  - The open/close morph is unchanged.
  - With Reduce motion on, rows move with the short ease and no spring.
- **Done when**: you can watch a full minute of reordering without any row
  overshooting its slot, and the three "unchanged" checks above hold.
