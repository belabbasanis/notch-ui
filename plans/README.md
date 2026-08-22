# Animation plans

Produced by the `improve-animations` skill against commit `cc6532d`. The craft
bar is Emil Kowalski's animation philosophy, via
`.agents/skills/improve-animations/AUDIT.md` and
`.agents/skills/review-animations/STANDARDS.md`, checked against his primary
writing ([7 Practical Animation Tips](https://emilkowal.ski/ui/7-practical-animation-tips),
[Great Animations](https://emilkowal.ski/ui/great-animations),
[CSS Transforms](https://emilkowal.ski/ui/css-transforms),
[Animation Vocabulary](https://animations.dev/vocabulary)).

Every plan is self-contained: exact file, exact line, exact curve, exact
duration. None of them modify motion the project has already settled — the
open/close morph, the materialize transitions and the gesture velocity handoff
described in `CLAUDE.md` "Motion rules" are explicitly out of scope in all five.

## Plans

| # | Title | Severity | Kowalski technique | Status |
| --- | --- | --- | --- | --- |
| [001](001-purple-sector-pop-in.md) | Make a session-best sector "pop in" from its own cell | MEDIUM | Pop in · Origin-aware animation | DONE |
| [002](002-countdown-escalation.md) | Escalate the session countdown as it runs out | MEDIUM | Stepped animation | DONE |
| [003](003-live-badge-pulse.md) | Give the LIVE badge a pulse | LOW | Pulse · Idle animation | DONE |
| [004](004-reorder-spring.md) | Take the bounce out of table reordering | MEDIUM | Layout animation | DONE |
| [005](005-grid-entrance-orchestration.md) | Orchestrate the grid's entrance | LOW | Stagger · Orchestration | DONE |

> **All five implemented** on top of the Figma `1040:21594` / `1040:21785`
> redesign, which landed after these plans were written. Three of them were
> reconciled against drift first: `TerminalCell.chip` now carries a
> `TerminalChipStyle` rather than a `Color` (001), `visibleRows` went 7 to 5
> (005), and `standings` gained the entrance stagger and the reorder
> transaction in the same pass so the two do not contend (004 + 005).

## Recommended order

`001 → 002 → 003 → 004 → 005`

Ordered by Kowalski's own frequency logic: rarest moments first, because those
are the only ones his frequency table permits delight for, and they carry the
most signal per unit of motion. 005 is last because it is the only one that
fires on every hover-open — the tier he argues *down* rather than up.

## Dependencies

None. All five are independent and can be executed in any order or in
parallel. They touch overlapping files but disjoint regions:

| File | 001 | 002 | 003 | 004 | 005 |
| --- | --- | --- | --- | --- | --- |
| `Sources/F1Theme.swift` | token | — | token | — | token |
| `Sources/TerminalPanel.swift` | `TerminalCellView` | `statusReadout`, `TerminalStatus` | `StatusBadgeView` | `standings` | `standings` |
| `Sources/QualifyingModels.swift` | — | `SessionClock` | — | — | — |
| `Sources/LiveQualifying.swift` | — | `terminalStatus` | — | — | — |
| `Sources/NotchViewModel.swift` | — | — | — | spring token | — |

004 and 005 both modify the `standings` computed property in
`Sources/TerminalPanel.swift:417`. If run in parallel, merge by hand — 004 adds
a `.transaction`, 005 rewrites the `ForEach` body. They do not conflict
semantically.

## Deliberately not planned

Carried over from the audit, still open:

- **No pause for the 6s table rotation** (`Sources/NotchViewModel.swift:291-311`).
  HIGH, accessibility. The standings ↔ eliminations rotation runs every 6s with
  no way to stop it, and reduced motion only softens the curve rather than
  suppressing the swap. WCAG 2.2.2 requires a mechanism for auto-updating
  motion lasting more than five seconds.
- **`F1Theme.pressScale = 0.94` is unused and off-value**
  (`Sources/F1Theme.swift:72-73`). Kowalski is specific: `0.97` on `:active`.
  The island's tap now advances the table and has no press feedback at all.
- **Dead stagger in `RacePanel`** (`Sources/RacePanel.swift:93-96`).
  `.animation(_:value: animating)` where `animating` is the literal `true` from
  `Sources/NotchContentView.swift:311`, so it never fires.
- **`DottedRule` rebuilds a `GeometryReader` mask per frame**
  (`Sources/TerminalPanel.swift:136-157`), ×3, during the open/close morph.
- **`.materialize(blur: 6)` on the 6s table swap**
  (`Sources/TerminalPanel.swift:443`). Kowalski's stated value for masking a
  crossfade is `2px`; 6 is emphasis, and the two tables are structurally
  identical so there is little to mask.
- **Row "gained a position" tint.** Blocked on plumbing — nothing retains a
  driver's previous position. See the scope note in
  [004](004-reorder-spring.md).
