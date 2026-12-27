# perch — architecture

perch is a keyboard-driven UI navigator for macOS. Activate via
hotkey → AX-enumerate the frontmost app's focused window → label
every clickable element → type a label to fire
`AXUIElementPerformAction(_, kAXPressAction)`.

The split into **Core / Adapter / App** is the central design
idea (same shape as
[stroke](https://github.com/akira-toriyama/stroke) and
[facet](https://github.com/akira-toriyama/facet)): the pure-logic
core knows nothing about AX, Carbon, or AppKit, so it can be
driven equally by a real `AXUIElementSource` (`PerchAdapterMacOS`)
or by a fixture (`SyntheticUIElementSource` in
`PerchAdapterTest`) in unit tests.

## Layers

```
┌─────────────────────────────────────────────────────────┐
│  PerchApp      @main, CLI argv, Controller wiring,      │
│                IPC observer for daemon --reload /        │
│                daemon --quit                             │  app
└──────────────────────┬──────────────────────────────────┘
                       │
              ┌────────┴────────┐
              │   PerchCore     │  pure logic:
              │                 │   - UIElement / Hint / HotkeyCombo
              │                 │   - Labeler (alphabet assignment)
              │                 │   - ModeKeys (what a key does in a mode)
              │                 │   - WalkPolicy, ElementFilter (what an AX walk keeps)
              │                 │   - PerchConfig (config.toml, decoded and checked by one spec)
              │                 │   - UIElementSource protocol (the seam)
              │                 │  no AppKit / AX / Carbon
              └────────┬────────┘
                       │
       ┌───────────────┴────────────────────────┐
       │                                        │
┌──────┴────────────────┐         ┌──────────────┴───────┐
│  PerchAdapterMacOS    │         │  PerchAdapterTest    │  adapter
│   AXSource            │         │   SyntheticUIElement │
│     (AX walk, dedup,  │         │   Source             │
│      Vision OCR,      │         │                      │
│      visible-children,│         │                      │
│      window-bounds    │         │   (no real AX;       │
│      filter,          │         │    feeds canned      │
│      multi-mode       │         │    elements)         │
│      AXPress /        │         │                      │
│      AXShowMenu /     │         │                      │
│      AXFocused /      │         │                      │
│      pasteboard)      │         │                      │
│   HotkeyMonitor       │         │                      │
│     (Carbon hotkey)   │         │                      │
│   KeyTap, ModeKeyTap  │         │                      │
│     (CGEventTap for   │         │                      │
│      key capture)     │         │                      │
│   HintMode            │         │                      │
│     (labels → action) │         │                      │
│   OverlayWindow       │         │                      │
│     (a panel for each │         │                      │
│      display: pills   │         │                      │
│      + frost)         │         │                      │
│   ScrollMode          │         │                      │
│     (vim-style scroll │         │                      │
│      via wheel evts)  │         │                      │
│   SearchMode          │         │                      │
│     (type-to-filter,  │         │                      │
│      digit picks)     │         │                      │
│   GridMode, NudgeMode,│         │                      │
│   DragMode            │         │                      │
│     (synthetic mouse  │         │                      │
│      events, no AX)   │         │                      │
│   (the only place that│         │                      │
│   calls AX or Carbon) │         │                      │
└───────────────────────┘         └──────────────────────┘
```

`PerchCore` defines `UIElementSource` — the protocol that emits
labelable elements and accepts an `act(id:as:)` call. The Controller
holds the real `AXUIElementSource` directly. Only the tests use the
synthetic source.

## The activation flow

```
hotkey shift+space  (or `perch overlay --activate` over DNC)
  │
  ▼
Controller.run(.activate)
  │
  ├─ source.enumerate()                  ← AX walk in Adapter,
  │                                        runs the filter chain
  │                                        (see "AX filter chain")
  ▼
Labeler.assign(elements, alphabet,
               prioritiseCenter,
               area) → [Hint]            ← pure logic, fully tested
  │
  ▼
CurrentMode.enter → HintMode.start()  ← installs the tap
  │                                     (CGEventTap), orders
  │                                     the panels front,
  │                                     returns immediately
  │
  ▼  user types "as"  (KeyTap swallows the keys; perch is
  │                    NEVER frontmost, so the target app
  │                    keeps focus. Modifier held during the
  │                    resolving keystroke selects the action
  │                    mode — see "Action modes" below.)
  ▼
HintKeys.press(key) → .resolve(Hint)  ← pure logic, fully tested
  │
  ▼
source.act("1234:7", as: action)
  │  .press      → AXUIElementPerformAction(_, kAXPressAction)
  │  .rightClick → AXUIElementPerformAction(_, kAXShowMenuAction)
  │  .focus      → AXUIElementSetAttributeValue(_, kAXFocusedAttribute, true)
  │  .copyTitle  → NSPasteboard.general ← element's title
  ▼
(focus is still where it was — perch never activated, so AXPress
 lands without a focus dance and `.copyTitle` doesn't disturb the
 user's caret)
```

Every clickable element gets a stable id within one enumeration
(`"\(pid):\(seq)"`). The adapter keeps a side-table
`[id: AXUIElement]` so `act(id:as:)` can look the live AX handle
up at dispatch time. The id is *not* stable across enumerations
— the side-table is cleared at the top of every `enumerate()`.

### Action modes

Modifiers held during the *resolving* keystroke pick the action.
Hint enumeration / overlay rendering are identical across modes;
only the dispatch verb at the end differs:

| Modifier | `HintAction` | AX call |
|---|---|---|
| *(none)* | `.press` | `kAXPressAction` (left-click equivalent) |
| `Shift` | `.rightClick` | `kAXShowMenuAction` (context menu) |
| `Cmd` | `.copyTitle` | `kAXTitle` (or `kAXValue`) → `NSPasteboard.general` |
| `Alt` | `.focus` | `kAXFocusedAttribute = true` (focus only, no fire) |
| `Cmd+Shift` | `.pressContinuous` | `kAXPressAction` + Controller re-enters hint mode (continuous-follow) |

`Ctrl` is reserved for the user's own shortcuts (Ctrl-C / system
bindings) and exits hint mode without swallowing the keystroke.

## The labeling algorithm

[Sources/PerchCore/Labeler.swift](../Sources/PerchCore/Labeler.swift)
assigns one or two-letter labels from a configurable alphabet:

- **≤ |alphabet| elements**: single-letter labels in alphabet order.
- **> |alphabet| elements**: reserve the *tail* of the alphabet as
  "prefix letters" — those letters appear **only** as the first
  character of a two-letter label, never as a single-letter label
  in their own right. The single-letter and two-letter spaces stay
  disjoint, so typing the first character of a two-letter label
  can never momentarily collide with a single-letter label.

The disjoint invariant is the same trick Vimium uses (see
参考資料 → 着想 in [CLAUDE.md](../CLAUDE.md)).

With `prioritise-center = true`, elements closer to the middle of
`area` get the earlier (home-row) letters. `area` is the display
with the focused window for hints, the primary display for the hints
of `--vision`, and the rectangle being divided for each level of a
grid. The reorder only
affects letter assignment, not the input ordering — the test
suite pins this contract.

## AX filter chain

AX trees for non-trivial apps (especially web-shell / Electron
apps like Cursor / VSCode / Slack) routinely contain hundreds of
role-bearing nodes that *aren't* visible click targets — wrapper
divs, scrolled-out content, hidden modal backers. Labeling all
of them gives the user a wall of pills floating over empty
space. `AXSource.enumerate()` composes five filters to whittle
the raw AX tree down to "what's actually on screen and clickable":

1. **`kAXVisibleChildren` walk** — when a container exposes
   `kAXVisibleChildrenAttribute`, recurse through it instead of
   `kAXChildrenAttribute`. Scroll areas / web areas / outlines
   honour the attribute and only return their visible subset,
   so we stop walking through scrolled-out subtrees before per-
   node attribute reads kick in. The walker also tracks whether
   it has crossed into an `AXWebArea`; once it has, the recursion
   depth ceiling lifts from 32 → 64 for the rest of that subtree.
   Chromium / WKWebView trees routinely bury clickable leaves
   40+ levels below the web-area root, well past the native cap
   — keep the cap for the rest of the native UI but relax it
   locally inside web content. Surfaces in the log as
   `ax: web-area entered at depth=N → maxDepth 32 → 64`.
2. **Role allow-list** — only nodes whose `kAXRole` is in
   `[behavior].roles` (Button, MenuItem, Link, Tab, …) survive.
   Inside an `AXWebArea` the list is `[behavior.web].roles`
   instead (`WalkPolicy.webRoles`), which inherits
   `[behavior].roles` when it is not set. A per-app `roles`
   override replaces only the list for outside web areas.
3. **`supportsPress`** — the node must advertise
   `kAXPressAction` or `kAXShowMenuAction`. Eliminates
   role-bearing-but-inert containers that web shells expose as
   "Button" without an actual click path.
4. **`insideWindow`** — the node's frame *centre* must be inside
   the focused window's bounds. The window bounds come from
   `CGWindowListCopyWindowInfo` (Quartz's view of what's on
   screen), intersected with `NSScreen.main.visibleFrame`
   (excludes menu bar + Dock). The latter clamp catches apps
   that over-report their AX window frame to span the full
   screen even when the visually-rendered window is smaller.
5. **`dedupNearOverlaps`** — when several nodes share the same
   top-left (within 8 points), keep the first depth-first hit
   and drop the rest. Either ancestor or leaf fires the same
   AX action, so collapsing the stack is safe.

Every enumerate writes two lines to `/tmp/perch.log`, which answer
most "pills outside / over wrong elements" reports:

```
ax: bounds cg=(…) ax=(…) → filter=(…)
ax: enumerated N hint(s) in <bundle-id>
```

With `PERCH_DEBUG` set, `ax: de-dup M → N` comes between them when
stage 5 dropped something.

## CLI surface

The command line is one sill `CLIKit.Grammar`, `PerchCLI.grammar` in
`Sources/PerchApp/PerchCLI.swift`; `perch --help` prints it and the
README's CLI table lists it for end users. It is a yabai-style
domain-verb grammar (`perch <domain> --<verb> [--<modifier> VALUE]`);
each domain takes exactly one verb. The architectural cut:

| Mode | Domain · verb |
|---|---|
| server | *(no domain)* — run the daemon (hotkey loop) |
| standalone | `config --validate` · `config --doctor [--json]` · `config --emit-schema` · `--help` · `--version` |
| standalone diagnostics | `ax --dump` · `ax --tree` (raw, pre-filter) · `ax --regions` (regional-mode candidates) |
| client (mode entry, DNC) | `overlay --<mode>` for each `ControlCommand` mode, with `--theme NAME` alone or on any of them |
| client (control, DNC) | `daemon --reload` · `daemon --quit` · `daemon --show` (reads the status file) |

Handlers return a `CLIKit.Outcome`; `CLIKit.finish` in `PerchApp.main`
is the one exit site. Exit codes are the family floor: 0 ok / 1 the
command failed / 2 usage (loud stderr, Rule of Repair: never a silent
fallback) / 3 no daemon running.

Verbose logging is not a flag: set the `PERCH_DEBUG` env var
(e.g. `PERCH_DEBUG=1 perch`) to mirror logs to stderr and enable
the per-walk trace. The dev launcher sets it; a brew/raw launch
stays quiet.

Client commands all talk to the running daemon via
`DistributedNotificationCenter` (notification name
`com.perch.app.control` — deliberately distinct from the bundle
id so the bundle id can change without breaking clients), through
sill DaemonKit's `DaemonLink` (`PerchApp.link`). A daemon is running
exactly when a process holds `/tmp/perch.lock`, which the daemon
locks for its whole life; a second daemon is refused (exit 1).
Client commands refuse with exit 3 if no daemon is running. The mode-entry
client flags exist so external triggers (Karabiner, skhd,
Raycast script commands) can drive any mode without giving up
perch's built-in Carbon hotkey, and so shell-script triggers are
cheap. **Every interactive mode is mutually exclusive** — hint /
scroll / search / regional / menu / windows / emoji / grid /
rgrid / nudge / drag / vision — because `CurrentMode` holds one
`ModeSession`, with the verb that entered it, and stops it before it
builds the next one. The verb of the mode that is up only stops it.

`daemon --show` is one-way the other direction: DNC can't reply, so
the daemon maintains a small status file at `/tmp/perch.status`
that `daemon --show` reads while the daemon runs (the file outlives
it).

## Keyboard input — the second seam

While the overlay is up, keyboard input is captured by `KeyTap`
([Sources/PerchAdapterMacOS/KeyTap.swift](../Sources/PerchAdapterMacOS/KeyTap.swift)),
a session-level `CGEventTap`. The earlier design used an
`NSEvent.addLocalMonitorForEvents` + transient `NSApp.activate(...)`
pair, which captured keys but stole focus from the underlying app
— after AXPress the caret blinked in the wrong window. The tap
swallows the typed letters by returning `nil` from its callback
without ever activating perch, so the target window stays key
throughout the hint flow.

What a key does is decided in `PerchCore`, where it is tested without
an event tap:

```
CGEvent ─ KeyTap ─→ KeyPress ─ ModeKeys ─→ KeyReply ─→ ModeSession.perform
          (adapter)  (Core)     (Core)      (Core)      (adapter)
```

- `KeyPress` holds the key code, the modifiers, and two characters: `typed`,
  which the held modifiers have changed, and `bare`, which the key types with
  no modifier. A label or a command is matched by `bare`, since on a US layout
  Option+`a` types `å` and Ctrl+`d` types a control character. Only a search
  query takes `typed`. A search digit and the chord leader match by either: on
  a French layout a digit needs Shift.
- `ModeKeys` answers the keys that mean the same in every mode, in this order:
  the cancel key, the peek key, then Ctrl. Ctrl with another key ends the mode
  and reaches the app, unless the mode claims it, as scroll mode does for
  Ctrl+`d` / `u` / `f` / `b`. Every other key goes to the mode's
  `KeyVocabulary` (`HintKeys`, `SearchKeys`, `GridKeys`, `ScrollKeys`,
  `NudgeKeys`, `DragKeys`).
- `KeyReply` says what to perform and whether the app receives the key.

`ModeKeyTap` installs the tap for one mode and resolves the key names of
`[hotkey].cancel` and `[overlay].peek-key`. `ModeSession` is the start and the
stop that every mode shares. Its stop calls the mode's `close()` before it
removes the tap, so drag mode releases the mouse button while no key can reach
the app.

When one mode follows another, `CurrentMode.enter` first has the last one leave
the screen (`makeWay()`) and only then reads the targets of the next, which can
take a second. The last tap keeps the keys that are typed meanwhile, and hands
them to the next tap when that one is up.

`KeyTap` runs on a thread of its own, and the mode answers on the main thread:

1. The callback swallows the key and returns at once. So a key that is typed
   while the main thread is busy does not reach the app.
2. After the callback has returned, the mode answers the keys in the order they
   were typed. The comment of `KeyTap` says what goes wrong with a mouse event
   that is posted earlier.
3. When the app is to get the key, the tap posts it again, and lets it pass
   when it comes back. The tap keeps a list of what it has posted. It writes no
   mark into the key: `eventSourceUserData` takes a value only once, so a key
   that chord has posted keeps chord's mark (macOS 26.5, measured on
   2026-12-24).

A modifier reaches the app at once, and so does the release of a key, with two
exceptions: the release of a key that the app gets is posted again behind its
press, and the mode answers the release of the peek key. Both hold only when the
tap has taken the press. The release of the hotkey that entered the mode passes:
a hotkey does nothing the next time when only one of its press and its release
is posted again.

The repeats of a key that is held down go where its press went. The app gets
them when it got the press, and a mode when it answered the press. A label held
with Cmd and Shift types nothing into the mode that is entered again, and a held
hotkey nothing into the mode that it entered. Hint and grid mode take a held key
as one press; search, scroll, nudge and drag mode act on each repeat.

When the oldest key has waited for its answer for
5 seconds, the tap drops the keys that it holds and leaves the keyboard to the
app, and the mode ends when the main thread is back.

## Multi-screen + display-coord conversion

`OverlayWindow` has a panel for **each connected display**, because
macOS draws a panel on one display only. It reads the displays each time
it is shown, and again when one comes, goes or moves while it is up.
`OverlayScene.part(on:)` gives each panel the pills that reach into its
display, so a pill across the edge of two displays is on both.

`SearchWindow` shows one panel, on the display with the focused window.
Every element that `--search` finds is on that display, and the lists of
the other search modes belong where the user looks.

`OverlayArea` (PerchCore) holds a display, or the union that `--grid`
divides, in two coordinate systems:

- `appKitFrame`, with y up from the bottom of the *primary* display:
  the frame of the panel.
- `cgFrame`, with y down from the top of the *primary* display: AX
  positions, mouse events, grid cells and the pills of `OverlayScene`.

On one display the two frames are equal, so code that uses the wrong
one looks right there. `OverlayAreaTests` holds the arrangements of
two displays in which they differ.

`OverlayCoords` (PerchAdapterMacOS) is where these frames are read
from `NSScreen`. The conversion is sill's `ScreenCoords`, which needs
the height of the primary display. `NSScreen.main` is the display with
the focused window, so its height is the wrong one to pass.

## Roadmap

All milestones below are **shipped**, except where one says so. Issue numbers link to the
canonical PR(s) on the GitHub project board (`perch roadmap`).

- **M1** — native AppKit / SwiftUI apps, vim-style hint pills
  with frosted-glass styling, AXPress dispatch, CGEventTap key
  capture (focus-preserving), CLI activation, action-mode
  modifiers (Shift / Cmd / Alt + Cmd+Shift continuous-follow),
  scroll mode, search mode, multi-screen support.
- **M2** — additional AX role coverage (treat `kAXChildren`-less
  custom views as labelable when they expose `kAXPressAction`);
  per-app behavior config (#37 — `[behavior."<bundle-id>"]`
  overrides `roles` / `min-size` / `auto-click-on-unique` per
  frontmost bundle, falling through to the global `[behavior]`
  for unset keys).
- **M2+** — Chrome / Electron / WKWebView coverage via the
  Chromium AX shim (#26 / #27): the walker lifts its depth
  ceiling once it crosses into an `AXWebArea`; the Controller
  pre-warms renderer-AX on Chromium app activation (#28) so the
  first hotkey after focus-change sees the populated page tree
  rather than just the browser chrome; `ax --tree` exposes
  the raw tree for diagnosing what AX actually reports for a
  given web shell. #38 generalises the bundle-id allow-list with
  *observation-based discovery*: when the walker encounters an
  `AXWebArea` in a bundle outside `chromiumPrefixes` (Books, Mac
  App Store, Slack notification flyouts, native apps with embedded
  WKWebView marketing panes), the bundle is promoted in-memory
  for the rest of the daemon lifetime so subsequent activations
  get the wake / prewarm path too.
- **M3** — regional hints (#34) — `perch overlay --regional` enters a
  hint-mode variant whose `UIElementSource.enumerateRegions()`
  walks the AX tree with `regionalRoles` (Group / Article /
  Section / SplitGroup / ScrollArea / Outline / Image), a
  200×100 frame floor, and no `kAXPressAction` requirement.
  Same overlay + label-resolution pipeline as hint mode;
  action-mode modifiers apply (Cmd → copyTitle is the headline
  use). `AXUIElementSource` shares the AX walk between hint and
  regional via a `WalkPolicy` struct.
- **M3+** — menu-bar search (#52) — `perch overlay --menu` reuses
  `SearchMode` against `UIElementSource.enumerateMenu()`, which
  walks `kAXMenuBarAttribute` recursively and emits each
  pressable menu item with its full `"File > Save As…"` path as
  the label. Renders matches as a centred vertical list (menu
  items have no on-screen frame until opened — the `.zero` frame
  rules out pill-over-element placement). The `SearchRenderMode`
  enum gates between pills and list at draw time. Companion
  ports: `overlay --windows` (#54, cross-app window switcher),
  `overlay --emoji` (#55, curated emoji picker), `overlay --search`
  fuzzy + synonyms (#53), scroll mode count-prefix + half/full-page
  bindings (#56), chord suffix actions (#57), AX shortcut annotation
  on `overlay --menu` pills (#58).
- **M4** — explicit AX-bypass dispatch family. `overlay --grid` (#66,
  M4-α) divides the screen into a labelled `cols × rows` grid;
  `overlay --rgrid` (#67, M4-β) drills recursively up to `max-depth`
  levels per pick; `overlay --nudge` (#68, M4-γ) is the arrow-key cursor
  walker for last-mile precision; `overlay --drag` (#69, M4-δ) does
  keyboard-driven mouseDown / move / mouseUp. The chord suffix
  family gained modifier-held synthetic clicks (`,m` / `,h` —
  #70, M4-ε) and multi-click (`,d` / `,t` — #72, M4-η).
  Sticky modifiers (#71, M4-ζ) were not built. Dispatch is synthetic `CGEvent`
  mouse events — the cursor visibly jumps; that's the carve-out
  for reaching AX-invisible UI (Figma canvas, Photoshop, web
  `<canvas>`).
- **M5** — Vision-OCR hint mode (#73): `overlay --vision` runs Apple
  Vision's `VNRecognizeTextRequest` on the main display capture
  and emits one `UIElement` per recognised string. Click is
  synthetic `CGEvent` at the centroid (no AX target). Requires
  the Screen Recording grant; latency 100-400ms on Apple Silicon.
- **M5+** — element-nested grid (#74): the `,g` chord, instead of
  clicking the resolved element, subdivides the element's frame
  with a `GridMode` instance. Small elements (under
  `[grid].nest-min-size`) fall back to AXPress.
- **Visual surface** (PRs #84-98, 2026-06) — theme palette
  (`[overlay].theme` — the shared sill catalog `canonicalThemeNames`
  + `[overlay.themes.<name>]` custom palettes); pill shape; 4 effect
  channels (appear / match
  / unmatch / narrow); neon border; sound; modifier badge
  (off / glyph / action); hot-reload of `~/.config/perch/config.toml`;
  hold-to-peek; per-app effect overrides; `overlay --theme <name>` CLI
  session override; `PerchConfig` sub-struct refactor (PR #89).

## References

- [capabilities.md](capabilities.md) — what every overlay does, the
  baseline that the move onto sill is measured against
- [CLAUDE.md](../CLAUDE.md) — non-obvious constraints to read
  before editing (the side-table-clearing policy, the disjoint
  prefix invariant, NSPanel non-activating-style rationale, …)
- [commit-convention.md](commit-convention.md) — where the commit
  message format is defined
- [stroke's architecture.md](https://github.com/akira-toriyama/stroke/blob/main/docs/architecture.md)
  — same hexagonal pattern, different domain (mouse gestures
  + cursor-anchored window target)
- [facet's architecture.md](https://github.com/akira-toriyama/facet/blob/main/docs/architecture.md)
  — same hexagonal pattern at a larger scope (window manager
  with pluggable backend)
