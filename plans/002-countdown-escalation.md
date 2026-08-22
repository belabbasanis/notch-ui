# 002 — Escalate the session countdown as it runs out

- **Status**: DONE
- **Commit**: cc6532d
- **Severity**: MEDIUM
- **Category**: Missed opportunities / Purpose & frequency
- **Estimated scope**: 2 files, ~50 lines

## Problem

The last thirty seconds of Q1 is the moment this whole layout exists for —
`Sources/QualifyingPreviewData.swift` says so in its own comment, naming the
fixture *"The last seconds of Q1 — the case the layout is really designed
for."* The readout looks identical at 8:14 and at 0:03. The only colour change
is binary and unrelated to time: green while running, red once a red flag stops
the clock.

```swift
// Sources/LiveQualifying.swift:154 — current
var terminalStatus: TerminalStatus {
    TerminalStatus(
        label: "\(phaseLabel) REMAINING:",
        value: clock.text,
        tint: clock.running ? F1Theme.Terminal.ok : F1Theme.Terminal.live
    )
}
```

The digits themselves already roll correctly — `.contentTransition(.numericText(countsDown: true))`
at `Sources/TerminalPanel.swift:383` — and the clock ticks once per second from
`Timer(timeInterval: 1, repeats: true)` at `Sources/LiveFeed.swift:249`. That is
Kowalski's "stepped animation", which he defines as *"an animation divided into
discrete steps, like a countdown timer"*. **Do not smooth it.** The step is correct.

## Target

Two additions, both state indication rather than decoration.

**1. Colour escalation.** Thresholds and colours, all already in the palette:

| Remaining | Colour | Token |
| --- | --- | --- |
| > 60s | green `#3af28b` | `F1Theme.Terminal.ok` |
| ≤ 60s | amber `#facc15` | `TrackFlag.yellow.color` (`Sources/QualifyingModels.swift:172`) |
| ≤ 15s | red `#ff1744` | `F1Theme.Terminal.live` |

A stopped clock (red flag) still overrides everything to `F1Theme.Terminal.live`,
exactly as today — that behaviour must not regress.

**2. A per-tick pulse for the final ten seconds.** Scale `1.0 → 1.06`,
**120ms**, `easeOut`. 120ms sits inside the 100–160ms button-feedback budget in
`.agents/skills/improve-animations/AUDIT.md`; anything longer collides with the
next tick.

```swift
// target — Sources/LiveQualifying.swift
var terminalStatus: TerminalStatus {
    TerminalStatus(
        label: "\(phaseLabel) REMAINING:",
        value: clock.text,
        tint: clock.tint
    )
}
```

```swift
// target — Sources/QualifyingModels.swift, inside `struct SessionClock`

/// How the countdown reads as it runs out. A stopped clock is red whatever
/// the time, because a frozen readout that looks healthy is worse than no
/// readout — see `running`.
var tint: Color {
    guard running else { return F1Theme.Terminal.live }
    if remaining <= 15 { return F1Theme.Terminal.live }
    if remaining <= 60 { return TrackFlag.yellow.color }
    return F1Theme.Terminal.ok
}

/// True for the final ten seconds of a running segment, when each tick
/// gets a pulse.
var isFinalCountdown: Bool { running && remaining > 0 && remaining <= 10 }
```

## Repo conventions to follow

- `SessionClock` already owns presentation logic for itself — `text` at
  `Sources/QualifyingModels.swift:194` formats the value. `tint` belongs
  beside it, not in the view.
- `TerminalStatus` is a plain value type carrying `label` / `value` / `tint`
  (`Sources/TerminalPanel.swift`, `struct TerminalStatus`). Keep it that way.
- Exemplar of a colour that changes with state:
  `Sources/QualifyingModels.swift:169` (`TrackFlag.color`).
- `SwiftUI` must be importable in `QualifyingModels.swift` — it already
  imports it (line 8).

## Steps

1. In `Sources/QualifyingModels.swift`, add `tint` and `isFinalCountdown` to
   `struct SessionClock` exactly as written under **Target**, directly below
   the existing `text` property.

2. In `Sources/LiveQualifying.swift:154`, replace the `tint:` argument with
   `clock.tint`. Leave `label` and `value` untouched. Update the doc comment's
   last sentence to describe the three-stage escalation.

3. In `Sources/TerminalPanel.swift`, add a stored property to `TerminalStatus`
   so the view knows whether to pulse:

   ```swift
   /// Set for the final ten seconds of a running segment.
   var pulses: Bool = false
   ```

   Give it a default so the existing `TerminalStatus.nextEvent(_:until:now:)`
   factory and the result panel keep compiling unchanged.

4. In `Sources/LiveQualifying.swift`, pass `pulses: clock.isFinalCountdown`
   in `terminalStatus`.

5. In `Sources/TerminalPanel.swift:374`, add the pulse to `statusReadout`.
   Use `phaseAnimator(_:trigger:)` — available on macOS 14, which is the
   deployment target — keyed on the whole-second value so it fires once per
   tick:

   ```swift
   Text(status.value)
       .font(F1Theme.Terminal.mono(TerminalLayout.statusSize, .bold))
       .foregroundStyle(status.tint)
       .contentTransition(.numericText(countsDown: true))
       .phaseAnimator(
           [1.0, 1.06],
           trigger: pulseTrigger
       ) { view, scale in
           view.scaleEffect(status.pulses && !reduceMotion ? scale : 1)
       } animation: { _ in
           .easeOut(duration: 0.12)
       }
   ```

   with, alongside the other computed properties on `TerminalPanel`:

   ```swift
   /// Changes once per tick while the final countdown is running, and never
   /// otherwise — so the pulse fires per second and stays still the rest of
   /// the time.
   private var pulseTrigger: Int {
       status.pulses ? Int(status.value.hashValue & 0xFF) : 0
   }
   ```

6. `TerminalPanel` already reads `@Environment(\.accessibilityReduceMotion)
   private var reduceMotion` — confirm it is in scope for step 5; if not,
   add it.

## Boundaries

- Do NOT change the tick cadence, the poll interval, or anything in
  `Sources/LiveFeed.swift` / `Sources/SessionFeed.swift`.
- Do NOT remove or alter `.contentTransition(.numericText(countsDown: true))`.
- Do NOT smooth the countdown into a continuous animation — the discrete
  one-second step is deliberate and correct.
- Do NOT change the red-flag behaviour: a stopped clock stays
  `F1Theme.Terminal.live` at any remaining value.
- Do NOT touch the result panel's `nextEvent` status path.
- Do NOT add dependencies.
- If the code at the cited lines does not match, STOP and report.

## Verification

- **Mechanical**:
  ```bash
  xcodegen && xcodebuild -project IslandF1.xcodeproj -scheme IslandF1 -configuration Debug -derivedDataPath build build
  ```
  Expect `** BUILD SUCCEEDED **`.
- **Feel check**: the bundled replay fixture can be cued to the end of a phase
  — see `ReplayFeed.startReplay(phase:lastSeconds:)` in
  `Sources/NotchApp.swift:171` and the debug menu in `Sources/NotchMenu.swift`.
  Start a replay at Q1 with `lastSeconds: 75` and watch the readout cross all
  three thresholds. Confirm:
  - Green → amber happens at 1:00, amber → red at 0:15.
  - Each of the final ten ticks gives one small scale bump that has finished
    before the next tick lands — no overlap, no compounding.
  - The digits still roll (they must not jump or crossfade as a block).
  - A red flag at any remaining value shows red immediately.
  - With Reduce motion on, colours still escalate and the scale pulse is gone.
- **Done when**: watching the last minute of a segment tells you it is the
  last minute without reading the number.
