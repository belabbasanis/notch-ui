# 003 — Give the LIVE badge a pulse

- **Status**: DONE
- **Commit**: cc6532d
- **Severity**: LOW
- **Category**: Missed opportunities / Purpose & frequency
- **Estimated scope**: 1 file, ~25 lines

## Problem

The badge above the grid is the only thing distinguishing a running session
from a finished one at a glance, and it is completely static. `LIVE` and
`FINISHED` differ only in their string and their tint.

```swift
// Sources/TerminalPanel.swift:184 — current
private struct StatusBadgeView: View {

    let badge: TerminalStatusBadge

    var body: some View {
        Text(badge.label)
            .font(F1Theme.Terminal.mono(TerminalLayout.statusBadgeSize, .bold))
            .foregroundStyle(badge.tint)
            .padding(.horizontal, TerminalLayout.statusBadgePaddingH)
            .padding(.vertical, TerminalLayout.statusBadgePaddingV)
            .background(
                RoundedRectangle(cornerRadius: TerminalLayout.statusBadgeRadius, style: .continuous)
                    .fill(badge.tint.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TerminalLayout.statusBadgeRadius, style: .continuous)
                    .strokeBorder(badge.tint, lineWidth: TerminalLayout.statusBadgeBorder)
            )
    }
}
```

Kowalski's vocabulary sanctions this exact case twice — **pulse**: *"a gentle
repeating scale or opacity change to draw attention"*, and **idle animation**:
*"subtle motion that plays while an element is waiting to be interacted with."*
Its purpose here is state indication, which his frequency table lists as a
valid reason to animate.

## Target

Pulse the **fill opacity only**. Two constraints decide the shape of this:

- **Not the text.** Pulsing 6.16pt bold type makes it unreadable.
- **Not scale.** This badge sits at the top edge of the user's screen for the
  entire session. His frequency principle — *"more often seen = shorter and
  subtler"* — rules out geometry here. Opacity is the subtle channel.

| Property | Value |
| --- | --- |
| Fill opacity | `0.12` ⇄ `0.22` |
| Period | `1.8s` per direction, autoreversing |
| Curve | `easeInOut` — he reserves it for "elements already on screen" |
| Applies to | `.live` only |
| Reduced motion | Static at `0.12` |

```swift
// target — Sources/F1Theme.swift, inside `extension F1Theme { enum Terminal { … } }`

/// The LIVE badge's idle pulse. Opacity only, and slow: this sits at the
/// top of the screen for a whole session, so it has to read as a heartbeat
/// rather than as something demanding attention.
static let livePulse = Animation.easeInOut(duration: 1.8).repeatForever(autoreverses: true)
```

## Repo conventions to follow

- Curve tokens live in `F1Theme` (`CLAUDE.md` "Motion rules" §5).
- `Sources/CircuitTrace.swift:17` documents a deliberate preference for a
  `TimelineView` clock over `repeatForever`, with the reason: *"the lap draw
  and the dot are constant, predetermined motions, so they should not compete
  with the interruptible spring driving the notch open and closed."* That
  reasoning is about **per-frame geometry**. This pulse is a single animatable
  opacity value and costs nothing per frame, so `repeatForever` is correct
  here. Record that divergence in a comment so the next reader does not
  "fix" it back.
- The badge only exists while the island is expanded (`TerminalPanel` is only
  built in the `.expanded` branch of `Sources/NotchContentView.swift`), so the
  repeating animation stops on its own when the notch closes. Do not add a
  manual lifecycle.
- Exemplar of reduced-motion branching on a view-side token:
  `Sources/TerminalPanel.swift:443`.

## Steps

1. Add the `livePulse` token to `F1Theme.Terminal` in `Sources/F1Theme.swift`,
   exactly as written under **Target**.

2. In `Sources/TerminalPanel.swift`, add to `StatusBadgeView`:

   ```swift
   @Environment(\.accessibilityReduceMotion) private var reduceMotion
   @State private var pulsing = false

   /// Only a running session breathes. A finished one holds still — the
   /// point of the badge is the difference between those two states.
   private var pulses: Bool { badge == .live && !reduceMotion }

   private var fillOpacity: Double {
       pulses && pulsing ? 0.22 : 0.12
   }
   ```

3. Replace the `.fill(badge.tint.opacity(0.12))` line with
   `.fill(badge.tint.opacity(fillOpacity))`.

4. Add the driver to the end of `body`, after the `.overlay(...)`:

   ```swift
   .animation(pulses ? F1Theme.Terminal.livePulse : nil, value: pulsing)
   .onAppear { pulsing = pulses }
   .onChange(of: pulses) { _, active in pulsing = active }
   ```

5. Leave the border, radius, padding, font and tint untouched.

## Boundaries

- Do NOT pulse the label text or the border stroke.
- Do NOT animate scale, position or size — opacity only.
- Do NOT pulse the `.finished` badge.
- Do NOT add `.animation(_:value:)` keyed on `vm.phase`, `vm.presentation` or
  `vm.slideIndex` (`CLAUDE.md` "Motion rules" §3). The `value: pulsing` above
  is local `@State` owned by this view and is not one of those.
- Do NOT change `TerminalStatusBadge`'s labels or tints.
- Do NOT add dependencies.
- If the code at the cited lines does not match, STOP and report.

## Verification

- **Mechanical**:
  ```bash
  xcodegen && xcodebuild -project IslandF1.xcodeproj -scheme IslandF1 -configuration Debug -derivedDataPath build build
  ```
  Expect `** BUILD SUCCEEDED **`.
- **Feel check**: open the island on a live session (option-click cycles the
  DEBUG demo states) and leave it open for a full minute. Confirm:
  - The badge breathes slowly enough that it never pulls your eye off the
    table. If you notice it while reading a lap time, it is too strong —
    reduce the top of the range from `0.22` to `0.18`.
  - The **text stays perfectly legible** throughout; it must not shift or dim.
  - The badge does not move or change size at all.
  - Switching to a finished session (result panel) stops the pulse dead.
  - Closing and reopening the island does not leave it stuck mid-pulse.
  - With Reduce motion on, the badge holds at `0.12` and never animates.
- **Done when**: you can tell live from finished from peripheral vision, and
  you stop noticing the pulse within ten seconds of looking at the table.
