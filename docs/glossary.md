---
title: perch glossary
tags: [glossary, macos, ax, hint]
repo: perch
aliases: []
---

# Glossary — perch's ubiquitous language

The normative document collecting the **canonical names** for every part of
perch. **Code, docs, commit messages, PR titles, and prompts to Claude Code all
use only the names listed here.** Synonyms breed drift: pick one name and use
it everywhere.

Canonical names are kept **in English**, in one-to-one correspondence with code
identifiers, config keys, and CLI flags (`UIElementSource`, `HotkeyMonitor`,
`[hotkey].active`, `ax --dump`, …).

When a term is missing, add it to this file in the same PR that introduces it.
When a term is renamed, rewrite the code, the docs, and this file **in the same
PR**.

> Entry format: **canonical name**, a 1–2 line definition, where it lives in
> config / code, and a `Don't call it:` line — the wrong names this entry
> replaces.

---

## Architecture overview

perch is a **hexagonal three-layer split**
([docs/architecture.md](architecture.md)). The diagram below shows the layers,
the main seams, and the path a hint-mode keystroke travels.

```mermaid
flowchart TB
  subgraph CORE["PerchCore — pure logic"]
    SOURCE["UIElementSource (port)"]
    LABELER["Labeler"]
    MODEKEYS["ModeKeys / KeyVocabulary"]
    LOG["Log"]
  end
  subgraph ADAPTER["PerchAdapterMacOS — AX + AppKit + Carbon"]
    AXENUM["AX 5-stage filter chain"]
    HOTKEY["HotkeyMonitor (Carbon RegisterEventHotKey)"]
    KEYTAP["ModeKeyTap / KeyTap (CGEventTap)"]
    SESSION["ModeSession (HintMode)"]
    OVERLAY["OverlayWindow / OverlayScene / OverlayView"]
    PRESS["AXUIElementPerformAction (kAXPressAction)"]
  end
  subgraph TEST["PerchAdapterTest — synthetic"]
    SYNTH["Synthetic UIElementSource"]
  end
  USER["User"]
  CTRL["Controller (PerchApp — app-layer orchestrator)"]
  HOTKEY -->|shift+space| CTRL
  CTRL --> AXENUM
  AXENUM --> SOURCE
  SOURCE --> LABELER
  LABELER --> SESSION
  SESSION --> OVERLAY
  USER -.keystrokes.-> KEYTAP
  KEYTAP -->|KeyPress| MODEKEYS
  MODEKEYS -->|KeyReply| SESSION
  SESSION --> CTRL
  CTRL -->|unique-match| PRESS
  PRESS -.AXPress.-> USER
  SYNTH -.tests.-> SOURCE
```

---

## Layers / modules

### PerchCore
**The pure-logic layer.** CoreGraphics is OK; AppKit / AX / Carbon never enter.
Unit-verifiable with XCTest.
- Location: [`Sources/PerchCore/`](../Sources/PerchCore/)
- Contains: `Models`, the `UIElementSource` protocol, `Labeler`, `ModeKeys` and
  the [[key vocabulary]] of each mode, `PerchConfig`, `log`
  (`Controller` is app-layer [`Sources/PerchApp/`](../Sources/PerchApp/);
  sill's `ConfigSchema` reads and decodes config.toml)
- **Don't call it:** domain layer, business logic

### PerchAdapterMacOS
**The OS adapter.** AX enumeration, Carbon `RegisterEventHotKey`, the `NSPanel`
overlay, and `AXPress` are all confined here.
- Location: [`Sources/PerchAdapterMacOS/`](../Sources/PerchAdapterMacOS/)
- **Don't call it:** native adapter, ax adapter, AX layer

### PerchAdapterTest
The adapter providing a **synthetic UIElementSource** for end-to-end labeling
tests.
- Location: [`Sources/PerchAdapterTest/`](../Sources/PerchAdapterTest/)
- **Don't call it:** mock adapter, fake adapter

### UIElementSource (port)
The **single seam** between Core and Adapter (the hexagonal port). `Controller`
holds the real conformer, `AXUIElementSource`, directly, and only the tests use
the synthetic one. A new enumeration strategy (Electron AX /
CGWindowList fallback, …) is added as a new conformer — never an `#if` inside
Core.
- Definition: [`Sources/PerchCore/UIElementSource.swift`](../Sources/PerchCore/UIElementSource.swift)
- **Don't call it:** element provider, ax source

---

## Domain model

### hint
**One click target shown on screen with a label.** The set of an AX
`UIElement` + its assigned `label` + a drawing rect. The protagonist of
`hint mode`.
- Code: the `Hint` value type, `Hint.label`
- **Don't call it:** target, marker, tag

### label
The **short string** (1–2 characters) assigned to a hint. Typing it in order
clicks that hint.
- Invariant: **single-letter labels never collide with the prefix of a
  two-letter label** (`Labeler` reserves the tail of the alphabet for prefix
  letters)
- Code: [`Sources/PerchCore/Labeler.swift`](../Sources/PerchCore/Labeler.swift)
- **Don't call it:** key, code, hint key

### UIElement
One clickable AX element. **`PerchCore` holds it as a value type**; the adapter
keeps a `liveById: [String: AXUIElement]` side-table and looks it up on
`act(id:as:)`. `AXUIElement` **never enters** Core.
- id format: `"<pid>:<seq>"` (`seq` is a monotonic counter scoped to one
  enumeration)
- **Don't call it:** ax element, ui node

### AX target
**The window hint mode acts on.** Resolved **exactly once** from
`NSWorkspace.frontmostApplication` at `activate()`; if focus moves afterwards,
perch keeps looking at the original AX target.
- **Don't call it:** focused window, active window, frontmost window (OK only
  when referring to the intermediate implementation step)

### action mode
**The resolution action selected by modifier keys**:
- no modifier → `.press` (default = `AXUIElementPerformAction(kAXPressAction)`)
- Cmd → `.copyTitle` / Alt → `.focus` / Shift → `.rightClick`
- Ctrl is **cancel** (protects system shortcuts)
- Resolution logic: `HintAction(flags:)` in
  [`Models.swift`](../Sources/PerchCore/Models.swift)
- **Don't call it:** modifier mode, chord, modifier combination

### unique-match
The behaviour that fires immediately **the moment the typed string matches
exactly one [[label]]**. Depends on the `single-letter` ≠ `two-letter prefix`
invariant.
- **Don't call it:** prefix match, instant fire

---

## Input / rendering

### HotkeyMonitor
The Carbon `RegisterEventHotKey` wrapper that owns the **activation trigger**.
An NSEvent global monitor is not used (it is passive and cannot swallow the
event, so the space would land in a focused text field).
- Config key: `[hotkey].active` (not `combo`)
- Code: [`Sources/PerchAdapterMacOS/HotkeyMonitor.swift`](../Sources/PerchAdapterMacOS/HotkeyMonitor.swift)
- **Don't call it:** activation hotkey, global hotkey (OK as the generic term)

### KeyTap
The `CGEventTap` used to **capture keys while a mode is up**. Captures keys
system-wide, returns `nil` to swallow them, and never activates perch. It has a
thread of its own, so a busy main thread leaks no key to the app. A mode
reaches it through `ModeKeyTap`, which joins it to the mode's [[key vocabulary]]
and is the one place that resolves `[hotkey].cancel` and `[overlay].peek-key`. The
reason `NSApp.activate` + an `NSEvent` local monitor are not used: it avoids
the UX oddity of focus being "lifted from under the user's feet".
- Code: [`Sources/PerchAdapterMacOS/KeyTap.swift`](../Sources/PerchAdapterMacOS/KeyTap.swift)
- **Don't call it:** key listener, key handler

### KeyPress
One key press as the modes read it: the key code, the modifiers, `typed` (the
character with the held modifiers) and `bare` (the character without them).
[[label]]s and commands match by `bare`; the query of [[SearchMode]] takes
`typed`.
- Code: [`Sources/PerchCore/KeyPress.swift`](../Sources/PerchCore/KeyPress.swift)
- **Don't call it:** key event, keystroke (OK as the generic term)

### key vocabulary
**What the keys of one mode mean**, as a pure state machine in `PerchCore`: a
`KeyVocabulary` such as `HintKeys` or `ScrollKeys`. `ModeKeys` wraps it with the
keys that mean the same in every mode (cancel, peek, Ctrl) and answers each
[[KeyPress]] with a `KeyReply`.
- Code: [`Sources/PerchCore/ModeKeys.swift`](../Sources/PerchCore/ModeKeys.swift)
- **Don't call it:** key bindings, key map, key handler

### ModeSession
**One activation of a mode**: the protocol with the start and the stop that
every mode shares. The stop runs the mode's `close()` before it removes the
tap.
- Code: [`Sources/PerchAdapterMacOS/ModeSession.swift`](../Sources/PerchAdapterMacOS/ModeSession.swift)
- **Don't call it:** mode controller, active mode object

### CurrentMode
**The mode that is up**, held with the `overlay` verb that entered it. It holds
at most one [[ModeSession]], which makes the modes mutually exclusive. Its
`enter` is the only way into a mode: the verb of the mode that is up ends it,
and any other verb takes its place.
- Code: [`Sources/PerchAdapterMacOS/CurrentMode.swift`](../Sources/PerchAdapterMacOS/CurrentMode.swift)
- **Don't call it:** mode manager, mode switcher

### HintMode
The [[ModeSession]] of one activation of hint, regional or vision mode. It
performs what `HintKeys` decides and draws through `OverlayWindow`.
- Code: [`Sources/PerchAdapterMacOS/HintMode.swift`](../Sources/PerchAdapterMacOS/HintMode.swift)
- **Don't call it:** overlay session, label mode

### OverlayWindow
The surface that shows the pills of hint mode and the grid: one click-through
panel (sill's `OverlayShell`) for each display. A mode tells it what to show; it
knows no key.
- Location: [`Sources/PerchAdapterMacOS/OverlayWindow.swift`](../Sources/PerchAdapterMacOS/OverlayWindow.swift)
- **Don't call it:** hint hud, overlay panel

### OverlayScene
What the overlay shows, as a function of the time: the pills, the pills that
leave, and the particles. It has no clock and knows no window.
- Location: [`Sources/PerchAdapterMacOS/OverlayScene.swift`](../Sources/PerchAdapterMacOS/OverlayScene.swift)
- Numbers of the motion: [`Sources/PerchAdapterMacOS/OverlayEffects.swift`](../Sources/PerchAdapterMacOS/OverlayEffects.swift)
- **Don't call it:** overlay state, overlay model

### OverlayView
The SwiftUI view that draws one display's part of an [[OverlayScene]]: the blur,
the pills, the pills that leave, the particles. Its clock (`EffectClock`) stops
when the last effect ends.
- Location: [`Sources/PerchAdapterMacOS/OverlayView.swift`](../Sources/PerchAdapterMacOS/OverlayView.swift)
- **Don't call it:** canvas, painter

### OverlayArea
The rectangle that a panel covers: one display, or the union of all of them. It
holds the rectangle in AppKit coordinates (`appKitFrame`, for the panel) and in
CG coordinates (`cgFrame`, for AX elements, grid cells and clicks).
- Location: [`Sources/PerchCore/OverlayArea.swift`](../Sources/PerchCore/OverlayArea.swift)
- **Don't call it:** screen rect, union frame (that is `appKitFrame` alone)

### pill
The **small rounded card** representing one [[label]]. sill's
`ThemedPillCanvasView` draws all of them in one `Canvas`, with the sizes that
`OverlayLook` gives it. Border / glow differ between idle and matched.
- **Don't call it:** chip, badge, hint card

### scale-in animation
The 150ms `0.85 → 1.0` ease-out-cubic scale-up animation when hint mode
starts. The blur grows with the pills.
- Config: `[overlay].anim-enabled`
- **Don't call it:** zoom-in, intro animation

### miss flash
The UI feedback that flashes the overlay red for 200ms while keeping the
unmatched keystroke in `typed`.
- Driven by: `OverlayWindow.playMiss`
- **Don't call it:** error flash, red flash

### theme palette
The palette expressing a [[pill]]'s background / primary / foreground + font
kind. The static catalog is the shared library **sill**'s `ThemeSpec`
(`canonicalThemeNames` — terminal / dracula / … plus the cross-app chomp /
rainbow); perch resolves it with one app-specific overlay on top (pill
translucency = `perchPillAlpha`, derived from sill's `isLight`) via
`perchThemeSpec`. The miss-flash colour uses sill's `error` role as-is.
`system` is perch's own dark-pill spec. User-defined palettes
(`[overlay.themes.<name>]` — see [[custom palette]]) are a full `ThemeSpec`.
The catalog is fully shared with facet (background / primary / foreground /
font all match).
- Location: [`Sources/PerchCore/Theme.swift`](../Sources/PerchCore/Theme.swift)
  (bridge) / sill's `Palette` module (catalog)
- Config: `[overlay].theme`
- **Don't call it:** colorway, skin, color theme

### pill shape
The [[pill]]'s body-geometry preset — pill / square / circle / underline /
tag. A knob orthogonal to the theme palette (colour).
- Config: `[overlay].pill-shape`
- Resolution: `OverlayLook` ([`Sources/PerchAdapterMacOS/OverlayLook.swift`](../Sources/PerchAdapterMacOS/OverlayLook.swift))
- **Don't call it:** pill geometry, hint shape

### appear effect
The animation when the overlay appears (off / pop / cascade / fade-in /
drop-in / bloom / random). `pop` is the 150ms scale-in (the old
[[scale-in animation]]). cascade adds a per-pill time offset for a wave feel.
- Config: `[overlay.effect].appear`
- Driven by: `OverlayScene.pills(at:)`
- **Don't call it:** intro animation, entry animation

### match effect
The animation played on the winning pill when a hint resolves. off / fade /
explode / drop / rise / slide-left / slide-right / vibrate / fireworks /
confetti / random. It starts after the action, so the click is never delayed.
- Config: `[overlay.effect].match`
- Driven by: `OverlayWindow.playMatch`
- **Don't call it:** resolve animation, click effect

### unmatch effect
The animation layered on top of [[miss flash]] (shake / vibrate / fade / drop /
…). Shares the red-flash window while the motion amplifies the "wrong!"
feedback.
- Config: `[overlay.effect].unmatch`
- Driven by: `OverlayWindow.playMiss`
- **Don't call it:** miss animation, error effect

### narrow effect
The animation of each pill that leaves as the typed prefix
narrows the set. fireworks / confetti auto-degrade to fade for load reasons.
- Config: `[overlay.effect].narrow`
- Driven by: `OverlayScene.leavingPills(at:)`
- **Don't call it:** filter animation, exit effect

### effect intensity
The **amplitude multiplier** for all effects (subtle 0.6× / normal 1.0× / bold
1.6× / wild 2.5×). Affects explode's scale factor / shake's swing / particle
velocity — not duration. Vocabulary shared with wand.
- Config: `[overlay.effect].intensity`

### duration scale
The **time multiplier** for all effects (0.1..5.0). 2.5+ for screencasts, 0.5
or below for the snappy crowd. The red-flash window follows it too.
- Config: `[overlay.effect].duration-scale`

### border cycle
The effect that cycles the neon border colour around each [[pill]] over time.
Since sill 1.10 it shares the **same** `Effects` as facet (`borderEffectFor` →
`resolveBorder`; the home-grown hue-rotation table is gone).
neon/cyber/vapor/kawaii blend each preset's palette; rainbow rotates the full
hue circle. One turn takes at least a second. perch gives the phase at 30 Hz;
the colour at a phase is sill's.
- Config: `[overlay.border]` (effect / glow / width / color-cycle-seconds)
- Driven by: `OverlayView`
- **Don't call it:** rainbow border, hue rotation

### modifier badge
The ⌃⌥⇧⌘ glyphs, with or without a verb, in each pill's top-right corner while a
modifier is held. The verb is what the mode does then: "Copy" / "Right" /
"Focus" / "Chain" in hint mode, "Move" / "Right" / "Chain" in the grid.
- Config: `[overlay].show-modifier-badge` (off / glyph / action)
- Text: [`Sources/PerchCore/ModifierBadge.swift`](../Sources/PerchCore/ModifierBadge.swift)
- Driven by: `ModeKeyTap`'s `onModifiers` → `OverlayWindow.setModifierFlags`
- **Don't call it:** modifier glyph, action label

### SoundPlayer
In charge of the match / unmatch / activate audio feedback. Accepts both macOS
system sound names (`NSSound(named:)`) and file paths (`~/foo.mp3` etc.,
tilde-expanded).
- Location: [`Sources/PerchAdapterMacOS/SoundPlayer.swift`](../Sources/PerchAdapterMacOS/SoundPlayer.swift)
- Config: `[overlay.sound]`
- **Don't call it:** audio feedback, sound effects manager

### config watch
The hot reload of `~/.config/perch/config.toml`: sill FileWatch's
`FileWatcher`, armed before the first load, calls
`Controller.reload(cause: "fs")` once per save (150 ms trailing debounce).
It follows the path through atomic saves and waits for a missing file or
directory. Its transitions log as `config-watch: …`.
- Location: `PerchApp.runServer` ([`Sources/PerchApp/Main.swift`](../Sources/PerchApp/Main.swift))
- **Don't call it:** ConfigWatcher, auto-reloader, file monitor

### PillPlacement
Where a pill goes on its element: `.elementTopLeft` (hint mode) or
`.elementCenter` (the grid).
- Location: [`Sources/PerchAdapterMacOS/OverlayLook.swift`](../Sources/PerchAdapterMacOS/OverlayLook.swift)
- **Don't call it:** pill anchor, label placement

### custom palette
A user-defined [[theme palette]] declared in an `[overlay.themes.<name>]`
section, with the **plural `themes`**: `[overlay].theme` is the key that selects
one, and TOML does not let one name be a value and a table. A palette cannot
have the name of a built-in theme.
- Config: the pill-bg / accent / text / miss / pill-bg-alpha / font fields of
  `[overlay.themes.<name>]` (resolved to a full `ThemeSpec`)
- Resolution: the palettes and the sill catalog are one set of names; a name in
  neither means `system`
- **Don't call it:** user theme, custom theme (custom palette is canonical in
  English too)

### theme override
The **session override** that swaps the theme dynamically via
`perch overlay --theme <name>`. Accepts a built-in name or a
[[custom palette]] name. Applies to every activation until cleared by
`daemon --reload` or `overlay --theme ''` (empty). `LiveConfig` holds the
config with the override applied, and every mode is given that one.
- Location: [`Sources/PerchCore/LiveConfig.swift`](../Sources/PerchCore/LiveConfig.swift)
- Use: temporarily switching to flashy mode for screencasts / presentations
- **Don't call it:** runtime theme, theme flag

---

## AX walk

### AX 5-stage filter chain
The five-stage filter of AX enumeration. Each stage exists to kill one
**concrete failure mode** of web-shell apps. The diagnostic log
`ax: bounds … → filter=…` is `log.line` (always on). `ax: de-dup M → N` is
`log.debug`, written only when stage 5 dropped something.
1. visible-children walk
2. role allow-list
3. `supportsPress`
4. `insideWindow` (Quartz bounds clamped to visibleFrame)
5. `dedupNearOverlaps`

Stages 4 and 5 look only at frames: they are `ElementFilter` in PerchCore.
- Details: [docs/architecture.md](architecture.md) "AX filter chain"
- **Don't call it:** ax pipeline, element filter (`ElementFilter` is stages 4 and 5 alone)

### `ax --dump`
The diagnostic command that **enumerates and prints every AX element perch
would [[label]] in the current frontmost app**. The first triage step for
"an element that should be visible doesn't get a hint" bugs.
- **Don't call it:** ax debug, dump elements

### `ax --tree`
The diagnostic command that prints the **raw AX tree of the focused window**
(depth-first, before the 5-stage filter). When `ax --dump` misses an expected
element, this separates "it never reached the AX layer" from "the filter
dropped it". Essential when investigating web shells (Chrome / Electron /
WKWebView).
- **Don't call it:** raw ax dump, full tree dump

### `ax --regions`
Enumerates the large containers [[regional mode]] would label, in the same
format as `ax --dump`. Used to check which containers get picked up when
tuning `[regional].min-width / min-height`.
- **Don't call it:** regional debug, container dump

---

## Additional modes

### ScrollMode
A parallel mode **mutually exclusive** with hint mode. Posts `CGEvent` wheel
events, which macOS gives to the window under the pointer, whichever window has
the focus. `gg` / `Shift+g` for top / bottom
(20 large notches, letting the OS clamp). Issue #56 added the **count buffer**
(`5j` → 5 notches, capped at 200) and the vim-orthodox
**`Ctrl+d` / `Ctrl+u` / `Ctrl+f` / `Ctrl+b`** bindings (`d` / `u` kept as
aliases).
- **Don't call it:** scroll feature, vim scroll

### SearchMode
A parallel mode mutually exclusive with hint mode. **Caches the AX enumeration
on entry** and filters in memory per keystroke (never re-enumerates). Digit
`1-9` resolution is enabled only while the match list is non-empty (so query
characters like "v2" / "API 3" survive).
- **Don't call it:** filter mode, search feature (OK as the generic term)

### SearchWindow
The window of the search modes, on the display with the focused window: two
panels that take turns, because macOS fades a closed one out before it shows it
again. It shows a `SearchView`: the query strip, and a numbered pill for each
match.
- Location: [`Sources/PerchAdapterMacOS/SearchMode.swift`](../Sources/PerchAdapterMacOS/SearchMode.swift)
- **Don't call it:** search panel, search canvas

### menu mode
Issue #52. The [[SearchMode]] variant that **fuzzy-searches the frontmost app's
whole menu bar**. `AXUIElementSource.enumerateMenu()` walks `kAXMenuBarAttribute`
recursively and enumerates every `AXMenuItem` with a path like
`"File > Save As…"`, rendered as `.verticalList`. Firing goes through the shared
`AXUIElementPerformAction(kAXPressAction)`. Reaches commands with no visible
UI (Safari's `Develop > Empty Caches`, …) from the keyboard. Entry:
`perch overlay --menu` (CLI only).
- **Don't call it:** menu launcher, command palette, `MenuMode`

### chord-suffix action mode
Issue #57 + #70 + #72. The part of `HintKeys` offering
**modifier-free alternative action selection** after a bare resolve (no
modifier). Enabled when `[chord].leader` (default empty = OFF) is non-empty.
Two phases: `<leader><action-char>`.

action-char mapping:
- `c` copyTitle / `o` revealInFinder / `u` copyURL / `s` speakTitle (#57)
- `m` synthCmdClick / `h` synthShiftClick (#70 / M4-ε)
- `d` doubleClick / `t` tripleClick (#72 / M4-η)
- `g` nestedGrid (#74 / M5+): re-subdivide the chosen element with GridMode —
  small elements fall back to AXPress

Each phase falls back to `.press` after `[chord].timeout-ms` (default 600ms).
`Esc` aborts the press itself. The modifier paths (Cmd / Shift / Alt /
Cmd+Shift) are unaffected and work as before. `m` / `h` / `d` / `t` are the
AX-bypass carve-out (`CGEvent` synthesis; `d`/`t` use
`kCGMouseEventClickState` 1/2/3 so macOS's `-[NSEvent clickCount]` reads a
genuine multi-click; the cursor does jump).
- **Don't call it:** keyboard chord, chord input (OK as the generic term)

### AX shortcut annotation
Issue #58. Draws each `overlay --menu` pill's **AX-bound keyboard shortcut**
(`⌘Q` / `⇧⌘N` etc., glyph order of the macOS menus, `⌃⌥⇧⌘🌐<key>`) in a dimmed
colour at the pill's right edge. `AXUIElementSource` reads `AXMenuItemCmdChar`
and `AXMenuItemCmdModifiers`, `MenuItemText.shortcut` writes them out (⌘ is
included unless the `noCommand` bit is set), and `UIElement.shortcut` holds the
result. `SearchView` ends the shortcuts of all rows at one edge; with
`[overlay].shortcut-badge = false` it leaves the column out.
`AXMenuItemCmdVirtualKey` / `AXMenuItemCmdGlyph` (function keys / Tab /
arrows) are follow-up work.
- **Don't call it:** menu hint, shortcut hint (OK as the generic term)

### DragMode (keyboard drag-and-drop)
Issue #69 (M4-δ). For **UI drag operations** hint mode can't reach (Finder
column resize / Safari tab reordering / NSSplitView / list reordering, …).
A two-phase state machine: `.positioning` (button not held, arrows nudge) →
`d` fires `leftMouseDown` → `.dragging` (arrows nudge + emit
`leftMouseDragged`) → `d` / space / Enter fire `leftMouseUp` → exit. Step
sizes match NudgeMode (bare 1 / Shift 10 / Alt 100 / Cmd screen edge).
**Esc is a "safe release", not a cancel** — Esc during `.dragging` fires
`mouseUp` before exiting (never leaves a `mouseDown` in the system input
queue).
- **Don't call it:** mouse drag, drag-drop mode (OK as the generic term)

### NudgeMode (arrow-nudge cursor)
Issue #68 (M4-γ). The **last-mile pixel adjustment** after
`overlay --grid` / `overlay --rgrid`. No OverlayWindow (the cursor is the
visual feedback); `NudgeKeys` alone interprets arrows + modifier steps (bare 1 /
Shift 10 / Alt 100 / Cmd screen edge) and drives
`CGWarpMouseCursorPosition` + a `mouseMoved` `CGEvent` (so hover updates).
`space` / `Enter` click → exit (modifier picks the button: bare left / Shift
right / Cmd middle). Ctrl is reserved by macOS Mission Control, so it has no
step binding.
- **Don't call it:** mouse keys, arrow cursor (OK as the generic term)

### vision mode
Issue #73 (M5). The [[HintMode]] variant that is the **final AX-bypass layer**.
It OCRs the primary display with Apple Vision's `VNRecognizeTextRequest` and
turns each recognized text region into a `UIElement` (id `"vision:<x>:<y>"`,
role `"VisionText"`, frame = the bounding box). Dispatch is a CGEvent centroid click (the same side-table-free
scheme as the emoji path — coordinates are encoded in the id itself). Needs
the Screen Recording TCC; when not granted, the ScreenCaptureKit capture fails
→ an empty enumeration as a silent fallback. Latency 100–400ms on Apple
Silicon, `.fast` recognition. `VisionCoords` turns Vision's boxes (fractions of
the display, y up from its bottom edge) into CG frames. Entry:
`perch overlay --vision` (CLI only).
- **Don't call it:** ocr hints, vision overlay (OK as the generic term),
  `VisionHints`

### GridMode (coordinate grid)
Issue #66 (M4-α) + #67 (M4-β). Hint mode's **AX-bypass fallback**, for regions
hint mode can't see (a Figma canvas / Photoshop / any custom-drawn UI). Splits
the screen union into `[grid].cols × [grid].rows` (default 12×8, clamped
2..32) and labels each cell with the existing `Labeler.assign(...)` (the same
alphabet as hint mode). Firing is **not AX but a `CGEvent` warp + mouse
down/up** (the cursor jump is an accepted design cost). Action mapping: bare →
left click / Shift → right / Cmd → warp only / Cmd+Shift → click + re-entry.
CLAUDE.md's rule against synthetic clicks lists its **deliberate carve-outs**
under "Mouse synthesis carve-out"; the grid is one of them.

The **`maxDepth` knob** switches between one level (`overlay --grid`, M4-α)
and recursive (`overlay --rgrid`, M4-β, default `[grid].max-depth = 3`,
clamped 1..10). In recursive mode: pick a label → drill; when the depth budget
runs out, terminal click. `Enter` goes terminal from any depth;
`Backspace` pops one level. One `GridMode` class covers both; Controller's
`enterGrid(_:maxDepth:frame:)` is the seam.
- **Don't call it:** mouse grid, coordinate picker (OK as the generic term)

### emoji picker
Issue #55. The [[SearchMode]] variant whose enumerator is
`UIElementSource.enumerateEmoji()` (the curated `EmojiTable.entries` as
`UIElement`s, id `"emoji:<glyph>"`). Rendered as `.verticalList`. Firing
**injects the Unicode directly at the caret via
`CGEvent.keyboardSetUnicodeString` without stealing focus** (the adapter
branches on the `emoji:` prefix) — **the pasteboard is never touched**. Only
`.copyTitle` puts the glyph on the pasteboard. The table is a curated set of
≈400 entries (the full CLDR ≈3700 is long-tail and deliberately not covered —
niche emoji are left to the OS picker). Entry: `perch overlay --emoji`
(CLI only).
- **Don't call it:** emoji typer, emoji search (OK as the generic term),
  `EmojiPicker`

### window switcher
Issue #54. The [[SearchMode]] variant whose enumerator is
`UIElementSource.enumerateWindows()` (every window of every running app).
Labels are `"<App> — <Window Title>"` (minimised windows get ` (min)`),
rendered as `.verticalList` (same reason as `overlay --menu` — a window picker
is frame-independent). Firing is **AX `kAXRaiseAction` +
`NSRunningApplication.activate`** (the adapter branches on the live AX role,
`AXWindow`) — not `kAXPressAction`. `.copyTitle` puts the whole `"App — Title"` on the
pasteboard (via the `customLabelById` cache). Entry: `perch overlay --windows`
(CLI only).
- **Don't call it:** window picker, window list, cmd-tab, `WindowSwitcher`

### regional mode
Issue #34. The [[HintMode]] variant that labels **large containers** (Group /
Article / Section / SplitGroup / ScrollArea / Outline / Image, frame >=
200×100). `UIElementSource.enumerateRegions()` runs the AX walk under a
different policy (no `kAXPressAction` requirement / a large-size floor / a
different role set). The overlay, label resolution, and action mode (Cmd →
copyTitle is the main use) are shared with hint mode. Entry:
`perch overlay --regional` (CLI only — no Carbon hotkey).
- **Don't call it:** region select, container hint, regional select,
  `RegionalMode`

### WalkPolicy
The per-enumeration filter knob handed to `AXUIElementSource`'s AX walker:
`nativeRoles` / `webRoles` / `minWidth` / `minHeight` / `requirePress`. Hint
mode and regional mode share the same walker; only the policy differs.
- Location: [`Sources/PerchCore/WalkPolicy.swift`](../Sources/PerchCore/WalkPolicy.swift)
- **Don't call it:** walk options, walker config

### SearchRenderMode
The enum choosing `SearchMode`'s **match-drawing strategy**.
`.pillsOverElements` is the classic `overlay --search` behaviour laying
numbered pills over each match's AX frame; `.verticalList` draws a centred
vertical list right under the query strip (required for `overlay --menu`,
whose frames are `.zero`). `SearchView` branches on this value.
- **Don't call it:** result layout, result mode

### SearchFilter
Issue #53. The **fuzzy subsequence ranker** of every [[SearchMode]]
variant. Per query token: synonym expansion → subsequence match over the
label → score (word-boundary +8 / consecutive +4 / single char +1, penalties
for gaps and leading skips). Returns the elements surviving an AND match of
all tokens in descending score; ties keep input order (the no-regression
guarantee that a single keystroke never shuffles the results). Pure PerchCore
logic.
- **Don't call it:** fuzzy filter, fuzzy ranker

### search synonyms
The **bidirectional synonym groups** defined in the `[search.synonyms]`
section. With `delete = ["remove", "trash", "rm"]`, typing **any form in the
group hits labels containing any of the others**. No need to remember the
canonical key (the key/value distinction is ignored during label lookup).
`SearchFilter.expand(...)` does the expansion, scored with a small penalty
relative to a direct match.
- **Don't call it:** alias dictionary, synonyms table (OK as the generic term)

---

## Configuration

### `config.toml`
The `config.toml` at the repository root is the **source-of-truth template**.
Users `curl` it into `~/.config/perch/config.toml`. **Read-only** (perch never
writes or auto-generates it).
- **Don't call it:** settings, preferences

### typo-tolerance policy
**A mistake in config.toml never breaks hint mode.** A number out of range stops
at the nearest bound, and any other value that a key cannot hold leaves the key
at its default. Each mistake is one line, with its place in the file, in
`/tmp/perch.log` and in `perch config --validate`, which exits 1. A file that
cannot be read or is not TOML is refused as a whole: the daemon starts on the
defaults, and a reload keeps the settings in use.
- Rules of each key: sill's `ConfigSchema`; perch declares its keys in
  [`Sources/PerchCore/PerchConfig+Spec.swift`](../Sources/PerchCore/PerchConfig+Spec.swift)
- Refused file: [`Sources/PerchCore/LiveConfig.swift`](../Sources/PerchCore/LiveConfig.swift)
- **Don't call it:** silent fallback, lenient mode

### per-app override
A `[behavior."<bundle-id>"]` section **overrides, per bundle id, `[behavior]`'s
`roles` / `min-size` / `auto-click-on-unique` and the four effects of
`[overlay.effect]`** (`match-effect`, …). Unset keys fall back to
the global values, so adding a section never erases the other keys (an
extension of the typo-tolerance policy). `AXUIElementSource.enumerate`,
`HintMode` and `OverlayEffects` resolve against the frontmost bundle via
`BehaviorConfig.effectiveX(for:)`.
- **Don't call it:** per-bundle config, app-specific settings

### WebArea discovery
**Promotes any bundle where the walker observed an `AXWebArea` to a runtime
allow-list** (`AXUIElementSource.discoveredWebBundles`). Targets
WKWebView-embedding apps missing from `RendererWake.chromiumPrefixes` (Books,
Mac App Store, Slack's notification flyout, native + embedded web views).
Session-lifetime (reset on daemon restart). Once promoted, the bundle passes
the `prewarm` / `enumerate` wake gates exactly like a Chromium bundle. The
triage surfaces are the `ax: WebArea in non-listed bundle <bid> → promoted`
line in `/tmp/perch.log` and the `discovered-web-bundles:` line in
`/tmp/perch.status`.
- **Don't call it:** runtime allow-list (general), dynamic detection

---

## Debugging / logging

### `PERCH_DEBUG`
The **only trigger for verbose logging** (an environment variable). There is
no `--debug` flag (unified with the facet / chord / wand / glance family).
`./run.sh` sets it.
- **Don't call it:** --debug, --verbose, log mode

### `/tmp/perch.log`
The file the process logger `log` (sill LogKit, `Sources/PerchCore/Logging.swift`)
appends to: `log.line` always, `log.debug` only with `PERCH_DEBUG` set. With
`PERCH_DEBUG` set, both levels are also mirrored to stderr.
- **Don't call it:** debug log, trace file

### `perch config --doctor`
The command that self-checks **macOS / Accessibility / config / daemon /
screens / frontmost / log file** in one go, as sill's `CLIKit.DoctorReport`
(`--json` for JSON). The most useful triage attachment for a bug report.
- **Don't call it:** healthcheck, sanity

---

## Rules for adding entries

- One canonical name per concept. If several names are in circulation, pick
  the winner in this file and list the losers on the `Don't call it:` line.
- Canonical names are written **in English**, keeping the exact spelling of
  code identifiers (`UIElementSource`, `HotkeyMonitor`, `OverlayWindow`).
- Keep a definition to **1–2 sentences**. Link behaviour details to the config
  section or the source file instead of re-explaining them here.
- A term overlapping an existing word (`hint` vs `label` vs `UIElement`, …)
  must carry a definition that makes the difference visible. If it stays
  ambiguous, pick a better canonical name.
