# Notch scaffold

Minimal macOS notch overlay: window + shape + open/close state machine. Roughly
150 lines of substance across five files, written from scratch after reading how
`TheBoredTeam/boring.notch` is put together.

This is a starting point, not a product. It deliberately has no music
integration, no settings, no multi-display fan-out, no gestures beyond a single
pull.

## Setup

There is no `.xcodeproj` here — generating one reliably outside Xcode is not
worth the fragility. To run it:

1. Xcode → **New Project** → **macOS** → **App**. Interface: SwiftUI. Language: Swift.
2. Delete the generated `ContentView.swift` and `<Name>App.swift`.
3. Drag everything in `Sources/` into the target ("Copy items if needed" on).
   Drag `Resources/notch-data.json` in too, and confirm it lands in the
   target's **Copy Bundle Resources** phase — `NotchData.load()` traps with an
   explanatory message if it doesn't.
4. In the target's **Info** tab, add `Application is agent (UIElement)` = `YES`.
   Without this you get a Dock icon and a stray app menu.
5. In **Signing & Capabilities**, turn **App Sandbox** off. Not strictly required
   for what's here, but you will want it off the moment you add media or
   accessibility access.
6. Build and run. Hover the notch.

Deployment target: macOS 14.

## The five files

| File | Responsibility |
|---|---|
| `NotchShape.swift` | The shape. Concave top corners, convex bottom, both radii animatable. |
| `ScreenMetrics.swift` | Physical notch measurement, display UUIDs, fixed canvas constants. |
| `NotchWindow.swift` | Borderless non-activating panel, above the menu bar, all Spaces. |
| `NotchViewModel.swift` | State machine and animation curves. One per screen. |
| `NotchContentView.swift` | Layout, hover debounce, the compact↔expanded morph. |
| `NotchApp.swift` | Entry point, window lifecycle, display reconfiguration. |

## The four decisions that matter

**The window never resizes.** It is created once at 700×320, transparent, and
all expansion happens as a SwiftUI frame change inside it. Animating the
`NSWindow` frame instead costs you the spring curve and produces visible tearing
at the screen edge.

**`animatableData` on the shape.** Without it the corner radii snap between
states while the frame animates, and the whole thing looks broken in a way
that's hard to diagnose.

**Asymmetric springs.** Overshoot opening (`dampingFraction: 0.80`), critically
damped closing (`1.00`). This is most of what makes the motion read as native.

**Debounced hover in both directions.** The notch sits under the menu bar, which
the pointer crosses constantly. Undebounced hover produces relentless spurious
open/close cycles.

## Known rough edges

These are real and you will hit them. Listed rather than papered over.

**Click-through.** The window is a 700×320 rectangle but only the notch body is
visible. SwiftUI generally declines hits on empty regions, but this is not
airtight — you may find clicks near the notch getting swallowed. The robust fix
is an `NSHostingView` subclass overriding `hitTest(_:)` to return `nil` outside
the notch rect. Not included because the correct rect depends on how you end up
laying out content.

**Fullscreen apps will cover it.** `NSWindow.Level` above the menu bar is public
API and works in normal use, but native-fullscreen windows get their own Space
and will occlude the panel. boring.notch works around this with a private
SkyLight call — `CGSSpace(level: 2147483647)` in their `NotchSpaceManager` —
which is undocumented, breaks across macOS releases, and permanently rules out
sandboxing and App Store distribution. Reach for it only if you decide you
actually need fullscreen coverage.

**External displays.** `ScreenMetrics` falls back to a synthetic 185×32 pill on
displays with no hardware notch. Whether that's the behaviour you want is a
product decision. Multi-display means one window and one view model per screen,
keyed by `displayUUID` — the scaffold only builds one.

**Menu bar overlap.** When closed and short, there can be a gap between the
notch bottom and the menu bar bottom where the desktop shows through.
boring.notch patches this with a transparent "chin" rectangle. Not replicated.

## Race content

The notch shows the next race and the top of the drivers' championship.

**Closed:** country flag, round number, countdown to lights out.
**Open:** the circuit trace, race identity, and three standings rows.

### What crossed over from Grid Atlas, and what didn't

Grid Atlas is Next.js/React; this is SwiftUI. **No components are shared** —
`CircuitTrace`, the standings rows and the motion-primitives were rewritten
here, not imported. What crosses is data and rules:

| From f1-atlas | How it arrives |
|---|---|
| `lib/circuits.ts` path data | `Resources/notch-data.json`, parsed by `SVGPath.swift` |
| `lib/races.ts`, `lib/sessions.ts` | same JSON — round, laps, lights-out UTC |
| `lib/standings.ts` top 3 + team colours | same JSON |
| Palette, type roles, motion curves | `F1Theme.swift`, transcribed with their reasons |

Regenerate the data from the f1-atlas repo:

```bash
node --experimental-strip-types scripts/export-notch.ts \
     ../island-f1/Resources/notch-data.json
node scripts/verify-notch-export.mjs ../island-f1/Resources/notch-data.json
```

The verify script is the one that matters. `SVGPath.swift` parses only absolute
`M`/`L`/`Z` because that is all `build-circuits.mjs` currently emits; if the
generator ever starts emitting curves, the notch would silently draw a broken
track. The script fails instead.

### `pathLength={1}` → `trim(from:to:)`

The web trace expresses the lap draw as `stroke-dashoffset` on a path with
`pathLength={1}`, so dash values are fractions of a lap. SwiftUI's `trim` is
already normalised the same way, so `1700ms linear` and the `0.012` dot length
carry over unchanged.

Constant motion (lap draw, circulating dot) runs off a `TimelineView` clock
rather than `repeatForever`, for the same reason the web app puts it in CSS
rather than JS: it shouldn't compete with the interruptible spring driving the
notch open and closed. The clock stops while the notch is closed — a resident
menu bar app should not tick every frame at nothing.

### These are not live race positions

Grid Atlas has no live timing data and none was invented. The three names are
the **drivers' championship** top three as of the last completed round, and the
panel is labelled `CHAMPIONSHIP · AFTER ROUND n`. The fastest-sector layout in
the reference screenshot is not reproducible from any data in either project.

## Live qualifying

The notch has two independent axes, not one enum:

```
presentation:  collapsed | expanded          ← geometry; hover, tap, pull
phase:         dormant   | live(Qualifying)  ← the world; clock and feed
```

They are orthogonal — a session can go live while the notch is expanded, and
collapsing it doesn't end the session. `NotchContentView` routes on the pair.
The collapsed *width* is a function of phase: dormant hugs the physical notch,
live grows an ear on each side (`NotchMetrics.liveEarWidth`).

**Collapsed live:** flag dot, phase, session clock on the left; the elimination
bubble on the right — `ALB │ OCO`, the last surviving car and the first
eliminated one, with the cut drawn between them. In Q3 nobody can be
eliminated, so it falls back to pole.

**Expanded live:** circuit trace, a large session clock, and a window of the
order *centred on the cut* rather than the top N. In Q1 the top eight are in no
danger and nobody is watching them.

### Seeing the states

Three ways, cheapest first.

**1. Xcode previews — instant, no fixture, no network.**
Open `NotchContentView.swift` and show the canvas (`⌥⌘↩`). The preview picker
lists all four routed states plus Q3. `LiveQualifying.swift` has an isolated
pill preview showing every variant stacked, and three panel previews.

**2. Click the island — the real notch, synthetic data.**
Run the app and **click the notch**. Each tap steps to the next state:

```
Dormant → Q1 running → Q1 final seconds → Q1 red flag → Q2 → Q3 → Dormant
```

Hover still expands and collapses, so tap was free to reassign. The same
states are in **menu bar → Demo state** if you want to jump straight to one.

Debug builds only, both of them — a release must never be one tap away from
showing invented lap times, and there it falls back to tap-to-expand.

**3. Replay — the real notch, a real recorded session.**
Needs the fixture downloaded (below). **Replay Q1 finish** cues 90 seconds from
the flag and runs at real speed.

To drive it from code, the mechanism is one call:

```swift
viewModel.apply(.live(someQualifyingState))   // or .dormant
```

Everything — pill width, routing, animation — falls out of that.

> Lap times in the previews and demo menu are **invented**
> (`QualifyingPreviewData.swift`). Driver codes, surnames and team colours are
> real, from `lib/standings.ts`. Anything claiming to be a result comes from a
> replayed or live feed.

### The feed

`SessionFeed` has two intended implementations. `ReplayFeed` plays a recorded
session against the wall clock; a future `LiveFeed` polls OpenF1. The views
never learn which is attached.

```bash
# in the f1-atlas repo
node scripts/fetch-quali-fixture.mjs --out ../island-f1/Resources/quali-fixture.json
node scripts/fetch-quali-fixture.mjs --list 2025    # other session keys
```

Default fixture is Zandvoort 2025 qualifying (`session_key=9916`) — the same
circuit as 2026 round 12. The menu bar has **Replay Q1 finish**, which cues 90
seconds from the flag.

Replay is not scaffolding. The next qualifying session is weeks out, and a live
UI you can observe for one hour, once, is a UI you cannot build.

### What is derived rather than assumed

**Q1/Q2/Q3 boundaries.** OpenF1 tags every race-control record with
`qualifying_phase`, and `SessionStatus` gives STARTED/FINISHED per phase. No
parsing of message text, no hardcoded 18/15/12.

**The elimination cut.** How many cars advance from Q1 is *unconfirmed for a
22-car 2026 grid*, so it isn't a constant. `QualifyingTimeline` measures it —
the number of distinct drivers who set a timed lap in Q2 is exactly the number
who survived Q1 — and logs a notice if the measurement disagrees with the
assumed 15/10. The measurement wins.

**The session clock.** A red flag stops it. Deriving the countdown from the
phase start alone would tick straight through a stoppage and show a confidently
wrong number, which is worse than showing nothing. The clock counts green-flag
time only, and `SessionClock.running` drives the UI to red so a stopped clock
never reads as a frozen app.

### Verified

The Zandvoort fixture **has no red flag** — only yellows. So the hardest path
is not covered by it. The phase-window, clock-freeze and bubble derivations
were instead transliterated and checked against a synthetic red-flagged Q1:
25 minutes wall-clock with a 7-minute stoppage yields an 18-minute green
duration, the clock holds at 13:00 across five minutes of red, and the bubble
resolves to P15/P16, P10/P11 and pole respectively.

Worth pulling a genuinely red-flagged session as a second fixture before
trusting that path in front of a live session.

### Known simplification

Deleted laps are not parsed. Race control emits `LAP DELETED` messages, but the
order comes from `/v1/position`, which already reflects the FIA's own
classification — so the standings are right even though the lap time shown for
a driver may be one the stewards later removed.

### Fonts

Grid Atlas uses Geist Sans and Geist Mono. Geist is not a system font on macOS,
so `F1Theme` currently maps to SF and SF Mono. To match exactly, add the Geist
`.otf` files to the target and change the two helpers in `F1Theme.swift`.

## Not verified

**This has not been compiled.** It was written and reviewed by hand; no macOS
toolchain was available. The geometry, the state machine and the AppKit flags
were checked against the documented APIs, but expect to fix something on first
build. Two spots most likely to need attention:

- `NotchWindow` subclasses `NSPanel` with only a custom initialiser. If the
  compiler demands `init?(coder:)`, add a stub that calls `fatalError`.
- The `DragGesture` callbacks touch the `@MainActor` view model. Under Swift 6
  language mode this may need explicit isolation; Swift 5 mode will be fine.

## Licensing

boring.notch is **GPL-3.0**. Nothing here is copied from it — the code was
written independently after reading their architecture — but if you go back and
lift code, your app inherits GPL-3.0.

`NotchShape` solves the same geometry problem as `MrKai77/DynamicNotchKit`,
which boring.notch's own shape is derived from. If you'd rather use a packaged
library than maintain this, that's the one to look at. **Verify its license
yourself** — I have not checked it.
