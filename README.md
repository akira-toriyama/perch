# perch

Keyboard-driven UI navigator for macOS. Press a global hotkey,
type a two-letter label, click anything — no mouse, no trackpad.

> Works in native Mac apps (AppKit / SwiftUI) and in web content:
> Chromium browsers, Electron apps and embedded web views.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![MIT](https://img.shields.io/badge/license-MIT-green)

## How it works

1. Press the hotkey (default: `shift+space`).
2. Every clickable element in the frontmost app gets a hint pill
   labeled with one or two letters — home-row keys (`asdf jkl;`)
   first, biased toward the center of the screen.
3. Type the label. perch fires `AXUIElementPerformAction` on the
   matching element. No synthetic clicks, no focus jumps.
4. Esc to cancel; type a non-matching letter to dismiss.

### Action modifiers

Hold one of these while typing the resolving label to change the
action:

| Modifier | Action | AX call |
|---|---|---|
| *(none)* | click | `AXPress` |
| **Shift** | right-click / context menu | `AXShowMenu` |
| **Cmd** | copy the element's title to the clipboard | pasteboard |
| **Alt** | focus only — don't fire | `AXFocused = true` |
| **Cmd+Shift** | click + re-enter hint mode for chained operations | `AXPress` + Controller re-arms |

Cmd-copy is useful for grabbing the visible name of a control
without retyping. Alt-focus is right for text fields you intend
to type into. Cmd+Shift is the continuous-follow chain mode —
open 5 PRs in a row, close 8 notifications, without re-pressing
the hotkey between each. Ctrl is left alone so system shortcuts
(Ctrl-A etc.) still work — pressing Ctrl while the overlay is up
cancels.

Roles covered out of the box: `Button`, `MenuItem`, `Link`,
`Tab`, `CheckBox`, `RadioButton`, `PopUpButton`, `TextField`,
`SearchField`, `TabGroup`, `MenuButton`. Edit
[`config.toml`](config.toml) to add or trim.

## Install

```sh
brew install akira-toriyama/tap/perch
curl --create-dirs -o ~/.config/perch/config.toml \
  https://raw.githubusercontent.com/akira-toriyama/perch/main/config.toml
perch                              # start the daemon
# grant Accessibility on the first run
```

Or build from source:

```sh
git clone https://github.com/akira-toriyama/perch
cd perch
./setup-signing-cert.sh            # persistent TCC identity (once; asks for your login password)
./run.sh                           # builds Perch-dev.app and launches
./install-cli.sh                   # symlink `perch` onto $PATH
```

`./install-cli.sh` prefers `Perch-dev.app` (what `./run.sh`
produces) and falls back to `Perch.app` (release). It picks the
first writable dir on your `PATH` from
`/opt/homebrew/bin` → `/usr/local/bin` → `~/.local/bin`.

## Configuration

`~/.config/perch/config.toml` is the only thing perch reads.
perch never writes to it.

```toml
[hotkey]
active = "shift+space"           # also: ctrl+alt+j, cmd+f1, ...
cancel = "esc"                   # dismiss hint mode; bare key, no modifiers

[labels]
alphabet = "asdfjklghqweruiopzxcvbnm"
prioritise-center = true         # closest-to-center element gets 'a'

[overlay]
theme = "system"                 # palette preset — see "Themes" below
accent = "system"                # accent override on top of theme; #rrggbb literal OK
pill-shape = "pill"              # pill / square / circle / underline / tag
font-size = 15                   # 8..32
blur-enabled = true              # frosted-glass background per pill
anim-enabled = true              # global motion kill-switch (off = no effects)
peek-key = "space"               # hold to hide the overlay (hint / grid only)
show-modifier-badge = "off"      # off / glyph / action — show ⌃⌥⇧⌘ on pill corner

# Animations — see "Effects" below for the kind vocabulary.
[overlay.effect]
appear         = "pop"           # entrance: off / pop / cascade / fade-in / drop-in / bloom / random
match          = "off"           # on resolve (winning pill only)
unmatch        = "off"           # on missed key (layered over red flash)
narrow         = "off"          # on prefix-filtered pills (the ones leaving)
intensity      = "normal"        # subtle / normal / bold / wild
duration-scale = 1.0             # 0.1..5.0 — global tempo multiplier

# Neon border (off by default).
[overlay.border]
effect        = "off"            # off / neon / cyber / vapor / kawaii / rainbow / random
glow          = true             # a soft bloom around the border
width         = 1.5
color-cycle-seconds = 3.0        # one turn of the border's colors; 0 holds them

# Audio feedback. Each value: system-sound name ("Tink" / "Pop" / ...)
# OR a file path ("~/foo.mp3" / "/path/click.wav"). Empty ("") silences.
[overlay.sound]
match    = ""                    # plays on resolve
unmatch  = ""                    # plays on miss
activate = ""                    # plays on hint mode entry
volume   = 0.5                   # 0..1

[exclude]
apps = []                        # bundle-id globs perch ignores (family shape)

[behavior]
auto-click-on-unique = true      # fire as soon as one candidate remains
roles = ["Button", "MenuItem", "Link", "Tab", ...]

# Per-app overrides — `roles`, `min-size`, `auto-click-on-unique`,
# AND any of the effect kinds (`match-effect`, `appear-effect`,
# `unmatch-effect`, `narrow-effect`). Unset keys fall through.
[behavior."com.google.Chrome"]
min-size = 20

[behavior."com.figma.Desktop"]
match-effect = "off"            # silence flashy effects inside Figma
```

### Themes

`[overlay].theme` picks pill background, accent, text, and font family
in one knob. The catalog is **shared with facet** (the [`sill`](https://github.com/akira-toriyama/sill)
theming library) — identical background / accent / text / font, so a
theme name carried over from a facet config paints the same. perch
layers its own pill translucency on top (light themes ride a higher
opacity so the pale fill stays legible under the frost).

- **Favorites**: `terminal` (classic green-on-black), `chomp` (arcade
  Pac-Man), `rainbow` (loud full-spectrum)
- **Reference**: `cobalt2`, `shades-of-purple`, `tokyo-hack`
- **Popular dark**: `github-dark`, `dracula`, `catppuccin-mocha`, `gruvbox`
- **Light**: `github-light`
- **Adaptive**: `system` (default — follows the macOS accent; the pill itself stays a dark frosted chip)
- **Special**: `random` (picks a built-in per `daemon --reload`)

Define your own under `[overlay.themes.<name>]`:

```toml
[overlay.themes.my-theme]
pill-bg = "#1a1a1a"
accent  = "#ff8800"
text    = "#ffffff"
font    = "rounded"

[overlay]
theme = "my-theme"
```

### Effects

`[overlay.effect]` has four channels, each with its own kind set —
entry kinds are distinct from exit kinds, and `match` / `unmatch`
swap one kind apiece (so the two read differently at a glance):

- **`appear`** — pills entering. Kinds: `off` / `pop` /
  `cascade` / `fade-in` / `drop-in` / `bloom` / `random`. Default
  `pop` (150ms scale-in). The exit-side kinds (`fade`, `explode`,
  …) are not kinds of `appear`.
- **`match`** — winning pill on resolve. Kinds: `off` / `fade` /
  **`explode`** / `drop` / `rise` / `slide-left` / `slide-right` /
  `vibrate` / `fireworks` / `confetti` / `random`.
- **`unmatch`** — missed-key feedback (layered on red flash).
  Same as `match` except **`shake`** replaces `explode`:
  `off` / **`shake`** / `fade` / `drop` / `rise` / `slide-left` /
  `slide-right` / `vibrate` / `fireworks` / `confetti` / `random`.
- **`narrow`** — pill exiting when filtered by the typed prefix.
  Same kinds as `match`. `fireworks` / `confetti` downgrade to
  `fade` at runtime (per-pill particle bursts on a dense set
  would emit hundreds simultaneously).

`intensity` (subtle/normal/bold/wild) scales amplitude.
`duration-scale` (0.1..5.0) scales tempo. Use ~2.5 for screencasts.

### Sound

`[overlay.sound]` accepts macOS system-sound names OR file paths:

```toml
[overlay.sound]
match    = "Tink"                # built-in macOS sound
unmatch  = "Sosumi"
activate = "~/Music/click.mp3"   # your own audio (mp3/m4a/wav/aiff)
volume   = 0.5
```

Reload after edits: `perch daemon --reload` (or just save — perch
watches the file for changes when running as a daemon).

The snippet above covers the most-edited knobs. The full reference
— including `[behavior].min-size`, `[behavior.web].roles` (web-context
role override), `[search.synonyms]` (fuzzy-match expansion), `[grid]`
density / depth / nest-min-size, `[chord]` leader + timeout, and
`[overlay].shortcut-badge` — lives in [config.toml](config.toml).
Every knob has a heredoc explaining what it does + the clamp range.

A mistake in the file does not stop perch. A number out of range stops
at the nearest bound, and any other value that a key cannot hold leaves
the key at its default. A file that is not valid TOML is not used at
all: perch keeps the settings it has, or starts with the defaults,
until the file is fixed. `perch config --validate` lists every mistake
with its line, except unknown keyboard keys and roles. So does `/tmp/perch.log`.

## CLI

| Command | Needs | Purpose |
|---|---|---|
| `perch` | — | run the daemon (agent; waits for the hotkey) |
| `perch config --validate` | — | check `~/.config/perch/config.toml` against the schema; exit 1 when it cannot be read, is not TOML or breaks the schema |
| `perch config --doctor [--json]` | — | health report (Accessibility, config, daemon, hotkey, screens, frontmost app, log file); `--json` prints the same report as JSON |
| `perch config --emit-schema` | — | print the config.toml JSON Schema (Draft-07) to stdout |
| `perch overlay --activate` | daemon | show hint overlay now (CLI alternative to the hotkey) |
| `perch overlay --scroll` | daemon | enter scroll mode (`j/k/d/u/gg/G`, `esc` to exit) |
| `perch overlay --search` | daemon | enter search mode (type text, `1-9` picks a match) |
| `perch overlay --regional` | daemon | enter regional mode — label large containers (article / pane / image) instead of every clickable leaf |
| `perch overlay --menu` | daemon | enter menu-search mode — fuzzy-match every menu bar item (deep / hidden commands incl.); pick with `1-9` |
| `perch overlay --windows` | daemon | enter cross-app window switcher — fuzzy-match every window across every running app; `1-9` raises the window and activates its owning app |
| `perch overlay --emoji` | daemon | enter emoji picker — fuzzy-match a curated emoji table by name; `1-9` types the glyph at the caret (Unicode injection — no pasteboard write) |
| `perch overlay --grid` | daemon | enter coordinate grid — divide the screen into labeled cells, type a label to warp the cursor + left-click via synthetic `CGEvent` (AX-bypass fallback for Figma canvas / Photoshop / custom-drawn UI) |
| `perch overlay --rgrid` | daemon | enter recursive grid — each label drills into the chosen cell up to `[grid].max-depth` levels (default 3). `Enter` clicks at the current cell center; `Backspace` pops one level |
| `perch overlay --nudge` | daemon | enter arrow-nudge cursor mode — arrows move cursor 1/10/100/edge px (modifier-stepped), `space` clicks + exits. The last-mile precision after `overlay --grid` or `overlay --rgrid` |
| `perch overlay --drag` | daemon | enter keyboard drag — nudge to A, press `d` to grab (mouseDown), nudge to B, press `d` again to release (mouseUp). For drag-and-drop, splitter resize, reorder, etc. |
| `perch overlay --vision` | daemon | enter Vision-OCR hint mode — Apple Vision text recognition on the main display, every visible word becomes a hint. Requires the Screen Recording grant. Use when AX is blind AND grid is too coarse (Figma layer panel labels, web canvas text). |
| `perch overlay --cancel` | daemon | dismiss whichever mode is up (hint / scroll / search / regional / menu / windows / emoji / grid / rgrid / nudge / drag / vision) |
| `perch overlay --theme NAME` | daemon | live theme override (built-in, `random`, or `[overlay.themes.<name>]` custom) — persists until `daemon --reload` or `overlay --theme ''` clears it. Alone, or with any overlay verb to apply it immediately: `perch overlay --activate --theme dracula` |
| `perch daemon --reload` | daemon | tell the running daemon to re-read config (clears any `overlay --theme` override) |
| `perch daemon --show` | daemon | print the active hotkey, alphabet and last activation |
| `perch daemon --quit` | daemon | terminate the running daemon |
| `perch ax --dump` | — | print every AX element perch would label in the frontmost app — for bug reports |
| `perch ax --tree` | — | print the raw AX tree of the focused window (depth-first, pre-filter) — for diagnosing web/Electron blind spots |
| `perch ax --regions` | — | same shape as `ax --dump` but for `overlay --regional` containers |
| `perch [<domain>] --help`, `-h` | — | help, for the tool or one domain |
| `perch --version`, `-V` | — | print the version |

`perch --help` prints the same list, generated from the one grammar the
CLI runs on (sill `CLIKit`); `perch <domain> --help` prints one domain's.

`overlay --activate` / `overlay --scroll` / `overlay --cancel` let you bind a different
trigger (Karabiner, skhd, Raycast script command) without giving
up perch's built-in hotkey, or trigger from scripts. One mode is up at
a time: the verb that entered it ends it, and the verb of any other
mode switches to that mode. Inside the
overlay, `Esc` always cancels — type a non-matching letter to
cancel too.

The grammar is yabai-style `perch <domain> --<verb> [--<modifier> VALUE]`.
Each domain takes exactly one verb; combining verbs (e.g.
`daemon --reload --quit`), giving a flag twice, using a flag outside its
domain, or a modifier its verb does not take exits 2 with one `perch: …`
line on stderr that points at the help — no silent fallback. A mistyped
domain or flag gets a "did you mean …?" hint, and a flag typed without its
domain (`perch --grid`) names the domain that has it. Values are
space-separated (`overlay --theme NAME`), never `--theme=NAME`.

Exit codes: `0` ok · `1` the command failed (config.toml does not parse
or breaks the schema, a `config --doctor` check failed, or `ax --*` has no
Accessibility grant or no frontmost app) · `2` usage error · `3` no daemon
running (an `overlay` / `daemon` verb).

Only one daemon runs at a time: it holds `/tmp/perch.lock` for as long as
it runs, and a second `perch` exits `1` naming the pid that has it. That
lock is also how every `overlay` / `daemon` verb finds the daemon, however
it was started (Perch.app, the brew symlink, a SwiftPM build).

### Scroll mode

`perch overlay --scroll` (bind it to a hotkey externally for one-key
entry) puts perch into scroll mode and intercepts:

| Key | Effect |
|---|---|
| `j` | scroll down one notch |
| `k` | scroll up one notch |
| `d` / `Ctrl+d` | scroll down half a screen |
| `u` / `Ctrl+u` | scroll up half a screen |
| `Ctrl+f` | scroll down a full screen |
| `Ctrl+b` | scroll up a full screen |
| `<digits>` | count prefix for the next motion (`5j` = 5 notches, `12k` = 12 up) |
| `gg` | jump to top |
| `Shift+g` | jump to bottom |
| `esc` (or the configured cancel key) | exit scroll mode |
| any other key | exit + let the key through |

The count prefix is capped at 200 so a typo (`999999j`) can't
pin the daemon. Count is consumed on motion fire, cleared on
Esc / unmapped key, and applied to `j` / `k` / `d` / `u` /
`Ctrl+f` / `Ctrl+b`. `gg` / `Shift+g` consume any pending count
but don't multiply (no useful "go to top 5 times"). Plain `d` /
`u` are kept as aliases for the vim canonical `Ctrl+d` /
`Ctrl+u`.

Scroll mode posts `CGEvent` wheel events, and macOS gives them to the
window under the pointer, like those of a real wheel. When another window
has the focus, that one does not scroll: move the pointer over it first.

### Search mode

`perch overlay --search` enters search mode for apps with many
clickables (Xcode, Logic, the System Settings sidebar). Type a
substring of the element's visible title; matching elements get
numbered pills `1` through `9` overlaid on them. Press a digit
to fire the action against that match.

| Key | Effect |
|---|---|
| any letter / number / punctuation / space | append to the query |
| `backspace` | drop the last char |
| `1` … `9` (when there are matches) | activate match #N |
| `Enter` | activate match #1 |
| `esc` (or the configured cancel key) | exit search mode |

The same modifier conventions from hint mode apply: `Shift+1`
right-clicks match #1, `Cmd+1` copies its title, `Alt+1` focuses
it without firing.

A digit typed when the match list is empty (no current matches)
is treated as a query character so you can still search for
"v2" / "API 3" / etc.

### Menu-search mode

`perch overlay --menu` enters a `overlay --search` variant whose target set is
**every menu bar item** in the frontmost app, recursively. Matches
are rendered as a Spotlight-style vertical list (menu items have
no on-screen position until macOS opens the menu, so per-item pill
placement doesn't apply).

Use it to reach deep / hidden commands by name without mousing
through the menu:

- Safari `Develop > Empty Caches` → type `"empt"` → press `1`
- Xcode `Editor > Refactor > Rename` → type `"rename"`
- System Settings sidebar items, app menus that need 3 levels of
  hover to reach — all surface in one keystroke + 1-9 pick.

Action-mode modifiers behave as in `overlay --search`: Cmd-1 copies the
menu path, Shift-1 opens its context menu, Alt-1 focuses without
firing, Cmd+Shift-1 fires + re-enters menu mode for chaining.

Each pill shows the AX-bound keyboard shortcut on the right
(e.g. `1  File > Quit  ⌘Q`) when one exists — a Superkey-style
learning loop: discover the native shortcut while picking the
menu item with `1-9`. Set `[overlay].shortcut-badge = false`
in `config.toml` to hide.

### Grid mode (AX-bypass)

`perch overlay --grid` is the explicit fallback for UIs that hint mode
**can't see**: Figma canvas, Photoshop, Logic, web `<canvas>`,
custom-drawn views. Instead of asking the AX layer where the
clickables are, perch divides the screen into a `[grid].cols ×
[grid].rows` grid (default 12×8) and labels each cell with the
same alphabet hint mode uses.

| Key | Effect |
|---|---|
| `<label>` | warp cursor to cell center + left click |
| `Shift+<label>` | warp + right click |
| `Cmd+<label>` | warp only (no click) — set up the cursor for `overlay --drag` |
| `Cmd+Shift+<label>` | left click + re-enter grid for chained operations |
| `esc` | exit silently |

Dispatch is **synthetic `CGEvent` mouse events**, not AX — the
cursor WILL visibly jump on click. That's the accepted trade-off
for reaching AX-invisible UI. Hint mode (`shift+space` /
`overlay --activate`) remains the snappy, no-cursor-jump default; reach
for `overlay --grid` only when hint mode can't help.

For pixel-precise targeting, **recursive grid** (`perch overlay --rgrid`)
drills into the picked cell instead of clicking immediately, up
to `[grid].max-depth` levels (default 3). Each level is 3×3 cells
by default, so on a 4K display the third one has cells of about
142×80 px. Raise `max-depth` for finer ones.

| Key | Effect (in `overlay --rgrid`) |
|---|---|
| `<label>` | drill into the chosen cell (until depth budget runs out, then click) |
| `Enter` | "good enough, click here" — terminal click at the current cell center |
| `space` (hold) | hide the grid to see what is under it (`[overlay].peek-key`) |
| `Backspace` | pop one level (return to parent grid) |
| `Shift` / `Cmd` / `Cmd+Shift` modifiers | same action mapping as `overlay --grid` — applied at click time |
| `esc` | exit silently |

### Arrow-nudge cursor (last-mile precision)

`perch overlay --nudge` is the cursor-movement complement to `overlay --grid` /
`overlay --rgrid`. After grid mode lands the cursor close to the target,
nudge mode walks it the rest of the way with arrow keys.

| Key | Effect |
|---|---|
| `←` `↑` `↓` `→` | move cursor 1 px (precision tweak) |
| `Shift+arrow` | 10 px (small step) |
| `Alt+arrow` | 100 px (medium step) |
| `Cmd+arrow` | jump to the edge of the screen union |
| `space` / `Enter` | left click at cursor + exit |
| `Shift+(space\|Enter)` | right click + exit |
| `Cmd+(space\|Enter)` | middle click + exit |
| `esc` | exit without clicking |
| any other key | exit + let through |

There's **no overlay** — the cursor is the visual feedback. If
you're not sure you're in nudge mode, `perch daemon --show` confirms.

Ctrl is intentionally NOT bound to a step size; Ctrl+arrow is
reserved for macOS Mission Control / Spaces shortcuts.

### Drag mode (keyboard-driven drag-and-drop)

`perch overlay --drag` performs UI drag operations that aren't reachable
through hint mode — Finder column resize, Safari tab reorder,
drag-to-select-text, NSSplitView drag, drag-to-reorder lists.

| Phase / Key | Effect |
|---|---|
| **`.positioning`** (cursor free) | |
| `arrow` (1/10/100/edge px via Shift/Alt/Cmd) | move cursor toward A |
| `d` | **grab** — fire `mouseDown` at current cursor → `.dragging` |
| `Esc` | exit silently (no drag started) |
| **`.dragging`** (button held) | |
| `arrow` | move cursor toward B + post `mouseDragged` so the receiving app updates drop-target highlight |
| `d` / `space` / `Enter` | **release** — fire `mouseUp` + exit |
| `Esc` | **safety release** — fires `mouseUp` first, then exits (don't strand a `mouseDown`) |

Pre-position the cursor with `overlay --grid` / `overlay --rgrid` for a coarse
jump, then `overlay --drag` to perform the actual operation; nudging
inside drag mode tunes the start / end points.

### Vision-OCR hint mode

`perch overlay --vision` is the **last AX-bypass layer**, complementing
`overlay --grid`. Where grid picks coordinates by labelled cells, vision
picks by **what the text says**: Apple Vision recognises every
visible string on the main display, perch labels each, and a
label pick warps the cursor + clicks at the recognised centroid.

Use when:

- Figma layer panel labels (AX is opaque)
- Web `<canvas>` text (Slides, Maps, in-browser editors)
- Image text in a PDF / screenshot viewer
- Game UIs / non-AppKit chrome

Requires the **Screen Recording grant**: System Settings →
Privacy & Security → Screen Recording → enable perch. Without
it the screen capture (ScreenCaptureKit) fails and the overlay
dismisses silently. First invocation prompts.

**Latency**: 100-400ms per invocation on Apple Silicon (one
screen capture + one Vision request, no per-keystroke
re-capture). Slow compared to hint mode (<30ms) but acceptable
for the deliberate fallback.

For v1, the dispatch supports left / right click, Cmd-click,
Shift-click, double / triple click via the same chord verbs
hint mode uses. `.copyTitle` / `.revealInFinder` /
`.speakTitle` are deferred — vision has no AX target so URL /
file / spoken-text source data isn't available.

### Window switcher

`perch overlay --windows` enters a `overlay --search` variant whose target set is
**every window across every running app**. Labels read
`"<App> — <Window Title>"` (`(min)` annotation for minimised
windows); matches render as the same Spotlight-style vertical
list as `overlay --menu`. Press a digit:

- `1` raises that window AND activates its owning app
  (`AXUIElementPerformAction(kAXRaiseAction)` +
  `NSRunningApplication.activate`).
- `Cmd-1` copies the full `"App — Window Title"` to the
  pasteboard.
- `Cmd+Shift-1` fires + re-enters window mode for chaining
  (raise five windows in a row without re-pressing the flag).

Where `Cmd+Tab` shows one tile per app and Mission Control needs
visual scanning, `overlay --windows` lets you reach any specific window
by name in one keystroke + digit.

### Chord-suffix action mode

Optional vim-style alternative to the modifier-based action map
(issue #57). After a bare-modifier hint resolve, perch can hold
the press briefly and route through a chord suffix instead:

| Chord | Action |
|---|---|
| `,c` | copy title (same as `Cmd+<label>`) |
| `,o` | reveal in Finder (file-URL elements only) |
| `,u` | copy URL (link / file elements) |
| `,s` | speak title via `AVSpeechSynthesizer` |
| `,m` | synthetic **Cmd-click** at the element center (open link in new tab, etc.) |
| `,h` | synthetic **Shift-click** (extend selection in multi-select lists / text ranges) |
| `,d` | synthetic **double-click** at the element center (word-select in text, "open" in Finder) |
| `,t` | synthetic **triple-click** (line / paragraph select) |
| `,g` | **nested grid** — instead of clicking, subdivide the picked element with a grid (M5+); small elements fall back to AXPress |

Default is **off** — set `[chord].leader = ","` in
`config.toml` to opt in. With chord mode on:

- Plain `<label>` still fires `.press` after `timeout-ms`
  (default 600ms) — no behaviour change beyond the slight wait.
- `<label>`, the leader, then a letter of the table fires the
  chord action.
- `Esc` during the chord wait aborts the press entirely.
- `Cmd+<label>` / `Shift+<label>` / `Alt+<label>` /
  `Cmd+Shift+<label>` still work as today — chord is a
  modifier-less alternative, not a replacement.

`,m` / `,h` (M4-ε) cross the AX-bypass carve-out: the cursor
visibly jumps to the element and a `CGEvent` mouse-click with
the modifier flag fires. `AXPress` doesn't honor modifiers, so
this is the only way to reach "Cmd-click to open in new tab"
through hint mode.

### Emoji picker

`perch overlay --emoji` enters a `overlay --search` variant whose target set is
a **curated emoji name table** (≈400 entries: faces, hands,
hearts, animals, food, weather, common symbols). Type the
name; matches render in the same Spotlight-style vertical
list as `overlay --menu`. Press a digit:

- `1` types that emoji at the focused field's caret. Dispatch
  uses `CGEvent.keyboardSetUnicodeString` (same approach the
  macOS built-in picker uses), so perch **never writes to the
  pasteboard** — your clipboard history stays clean.
- `Cmd-1` copies the glyph to the pasteboard instead (your
  explicit ask).
- `Cmd+Shift-1` types + re-enters the picker (insert several
  emoji in a row without re-pressing the flag).

The table is intentionally curated — the long tail of CLDR
(≈3700 entries) is rarely typed by name; niche emoji are
easier to reach via the system picker (`Ctrl+Cmd+Space`).
File an issue to add an entry you typed and didn't find.

### Regional mode

`perch overlay --regional` labels **large containers** (article / pane /
image / sidebar) instead of every clickable leaf — for "select
this article" / "copy this image" / "focus that pane" tasks.

The same labels and modifier conventions from hint mode apply,
just with bigger pills on bigger targets:

- `a` (no modifier) — press the container (rarely useful for
  non-pressable groups)
- `Cmd+a` — **copy the container's title** to the pasteboard
  (the headline use case)
- `Shift+a` — open its context menu
- `Alt+a` — focus it without firing
- `Cmd+Shift+a` — press the container + re-enter regional mode

Element selection: `AXGroup` / `AXArticle` / `AXSection` /
`AXSplitGroup` / `AXScrollArea` / `AXOutline` / `AXImage`,
filtered to frame >= `[regional].min-width` × `min-height` (default
200×100 points; both knobs are individually configurable and clamp
to >= 0). `kAXPressAction` is **not** required (regional picks are
typically copy / focus).

### Verbose logging

perch always writes to `/tmp/perch.log`. Start it with the
`PERCH_DEBUG` environment variable set to also mirror every log
line to stderr and enable the verbose per-walk trace:

```sh
PERCH_DEBUG=1 perch
```

The dev launcher (`./run.sh`) sets `PERCH_DEBUG` for you; a
normal/brew launch sets nothing and stays quiet.

## Development

```sh
swift build                      # compile (CommandLineTools works)
swift test                       # tests — needs Xcode
./run.sh                         # Perch-dev.app + log tail (dev loop)
./run.sh --no-tail               # same, skip the tail
./run.sh --release               # Perch.app (pre-publish verify)
./stop.sh                        # kill every running instance
perch config --doctor            # health check (accessibility, screens, …)
perch ax --dump                  # list AX elements perch would label
perch ax --tree                  # raw AX tree, pre-filter (web triage)
perch ax --regions               # list containers `overlay --regional` would label
```

Architecture: hexagonal Core / Adapter / App split (see
[docs/architecture.md](docs/architecture.md)). Same shape as
[stroke](https://github.com/akira-toriyama/stroke) and
[facet](https://github.com/akira-toriyama/facet).

Triaging a bug? Start with
[docs/debugging.md](docs/debugging.md) and
[docs/troubleshooting.md](docs/troubleshooting.md) — both list
the diagnostic commands, the log-line format, and the bug
signatures we've already seen.

Commit convention: the patterns in [glyph.toml](glyph.toml)
([CONTRIBUTING.md](https://github.com/akira-toriyama/.github/blob/main/CONTRIBUTING.md)).
Install the local hook, once per clone:

```sh
glyph hook install
```

## License

MIT — see [LICENSE](LICENSE).
