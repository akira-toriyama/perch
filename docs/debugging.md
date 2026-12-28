# Debugging perch

perch is **headless** (`LSUIElement`, no Dock icon, no menubar
item). Every observable signal is either in
[`/tmp/perch.log`](#the-log-file) or in one of the standalone
diagnostic commands below.

## The five-second triage

```sh
perch config --doctor    # accessibility, screens, frontmost, log file
perch ax --dump          # exactly what perch would label right now
perch ax --tree          # the raw AX tree (pre-filter) of the focused window
perch ax --regions       # what `perch overlay --regional` would label (issue #34)
tail -F /tmp/perch.log   # live event stream
```

If a bug report has these three outputs attached, 90% of the time
the cause is visible without launching anything else.

## Standalone diagnostic commands

### `perch config --doctor`

Health report covering the things that most commonly go wrong.
Every line is bug-report-grade information:

```
perch doctor
  ·  macOS          Version 26.1 (Build 25B78)
  ✓  Accessibility  granted
  ✓  Config         /Users/…/.config/perch/config.toml
  ·  Daemon         running (pid 4954)
  ·  Hotkey         shift+space
  ·  Cancel key     "esc"
  ·  Alphabet       "asdfjklghqweruiopzxcvbnm" (24 chars)
  ·  Roles          11
  ·  Screens        2 connected
                    0: 0,0 5120×2160 (main)
                    1: -1440,-196 1440×900
  ·  Frontmost      com.google.Chrome (pid 38558)
  ·  Log            /tmp/perch.log (12345 bytes)
```

`✓` / `✗` lines are verdicts: Accessibility, and a config.toml that
does not parse or breaks the schema. Exit 1 if either fails, else 0.
`·` lines are facts and never fail the report (a missing config.toml
means the built-in defaults apply). `perch config --doctor --json`
prints the same report as JSON.

### `perch ax --dump`

Walks the frontmost app's AX tree through perch's full filter
chain and prints each surviving element on one line:

```
perch dump-ax → com.apple.calculator (pid 12345)
found 23 labelable element(s):
    1  Button          (   22,  129   33×  40)  "AC"
    2  Button          (   80,  129   33×  40)  "±"
    3  Button          (  138,  129   33×  40)  "%"
    …
```

**If the element you expected appears in the list:** the bug is in
label assignment or overlay rendering. Continue with `PERCH_DEBUG=1` +
log inspection.

**If the element doesn't appear:** the bug is in the AX walk or
the filter chain. Re-run perch with `PERCH_DEBUG=1` and watch
`/tmp/perch.log` for the per-stage drop reasons (`ax: de-dup M → N`,
the `bounds … → filter=(…)` rect, etc.). When the missing element
sits inside a web view (Chrome / Electron / a WKWebView host), the
next command is the one to reach for — `ax --dump` only shows
nodes that made it through the role + press-support filters, and
a web area might not be exposing any clickable leaves at all yet.

### `perch ax --tree`

Walks the focused window's **raw** AX tree depth-first and prints
one line per node — pre-filter, regardless of role or press
support. Shows what AX itself sees before perch decides what to
label:

```
perch dump-ax-tree → com.google.Chrome (pid 38558)
[d=0] Window (3080,  275 1708×1511)  kids=8 vis=8  actions=[Raise]
  [d=1] Group  (3080,  275 1708× 100)  kids=12 vis=12  actions=[·]
    [d=2] Button (3520,  290   40× 40)  kids=0 vis=0  actions=[Press]  "New tab"
    …
  [d=1] Group  (3080,  375 1708×1411)  kids=1 vis=1  actions=[·]
    [d=2] WebArea  (3080, 375 1708×1411)  kids=42 vis=18  actions=[·]  *WEB*  "https://github.com/…"
      [d=3] Group  …
      …
--
nodes: 187  web-areas: 1  depth-clipped: 0
```

The `*WEB*` marker flags AX web-area roots; the walker lifts its
depth ceiling from 32 → 64 once it crosses one (web DOM trees
routinely bury clickable leaves 40+ levels below the root, well
past the native cap).

**If the element isn't anywhere in the raw tree** (no entry, no
ancestor that mentions it): the AX backend is hiding it. Chrome's
renderer accessibility is lazy — first activation of an AX client
on a page can take a beat to populate; for Electron apps the
content area may have to be focused at least once. The fix isn't
in perch's walker. **If the element IS in the raw tree but doesn't
appear in `ax --dump`:** the filter chain dropped it — usually the
role allow-list (the node's role isn't in `[behavior].roles`) or
press support (the node didn't advertise `kAXPressAction`).

### `perch ax --regions`

Sibling of `ax --dump` for regional hint mode (issue #34). Lists
every large container `perch overlay --regional` would label, with the
current `[regional].min-width` / `min-height` floor applied. Same
output shape as `ax --dump`:

```
perch dump-regions → com.apple.News (pid 1234)
found 7 labelable element(s):
    1  Group           ( 0,  84  890× 615)  "Top Stories"
    2  Article         ( 0, 700  890× 480)  "Lead article"
    3  Group           (890,  84  390× 615)  "Sidebar"
    …
```

Use it to tune the regional floor for a specific app: if Books
labels nothing, lower the floor; if a GitHub timeline labels every
post, raise it.

### `perch config --validate`

Reads `~/.config/perch/config.toml` as the daemon does and prints the
lines that the daemon puts in the log. Exit 1 with every reason on
stderr when the file cannot be read, is not TOML or breaks the schema
(an unknown key or table, a wrong type, an out-of-range value); exit 0
with a one-line summary of the config when the daemon uses the file as
it is written. Useful in `pre-commit` hooks if you edit the config in
version control.

```
perch: overlay.font-size (config.toml:12:13): must be ≤ 32 (got 99), so 32 is used
perch: overlya (config.toml:40:1): unknown table 'overlya'
```

### `perch daemon --show`

Reads `/tmp/perch.status` (the file the daemon writes on every
hotkey / activation / reload). Exit 3 if no daemon is running — no
process holds `/tmp/perch.lock` — even when an old status file is
still there.

## The log file

Both the agent and the standalone diagnostic commands write to
`/tmp/perch.log`. There are two log levels:

- `log.line` — always written. Operational events: hotkey
  bound / unbound, daemon start / quit, overlay show / hide,
  config reloads (`config: reloading (fs)` after a save, `(ipc)`
  after `daemon --reload`), what is wrong in config.toml (the lines of
  `config --validate`, after `config: `), the watcher's
  `config-watch: …` transitions, and every AX enumerate's `bounds` +
  `enumerated N` lines. A file that is refused adds
  `config: keeping the settings in use until the file is fixed`, or
  `config: running on the defaults until the file is fixed` at the
  start.
- `log.debug` — written **only** when the process (daemon or a
  standalone command) is started with the `PERCH_DEBUG` env var
  set; the line carries `DEBUG` after the time. Per-walk decisions
  and each step of a drag.

The logger is sill LogKit's (`Sources/PerchCore/Logging.swift`). Each
line is `<ISO-8601 time> message`; the file is held open in append
mode, so the daemon and a CLI command interleave whole lines.

The diagnostic line every AX enumeration emits is the most
important one to know how to read:

```
2026-05-25T00:46:41.328Z ax: bounds cg=(3080,275 1708×1511) ax=(3080,275 1708×1511) → filter=(3080,275 1708×1511)
2026-05-25T00:46:41.476Z ax: enumerated 83 hint(s) in com.google.Chrome
2026-05-25T00:46:41.476Z overlay: 83 pill(s), 83 on (0,0 5120×2160)
```

- `cg=…` — what `CGWindowListCopyWindowInfo` reported for the
  topmost normal-layer window of the frontmost app. The Quartz
  ground truth.
- `ax=…` — what AX `kAXPosition`+`kAXSize` reported for the
  same window. For most apps this matches `cg`; for some
  Electron / web-shell apps `ax` over-reports (entire screen).
- `→ filter=…` — the rect actually used for the
  `insideWindow` check. It's the chosen base (cg if available,
  else ax) intersected with `NSScreen.main.visibleFrame` so
  menu bar and Dock are clipped out.
- `enumerated N hint(s)` — count after every filter has run.
- `overlay: N pill(s), M on (…), …` — how many pills are up, and
  for each connected display its CG frame and how many of the pills
  reach into it. Useful for "pills are nowhere visible" reports:
  it names the display that has them. A display that comes, goes or
  moves while the overlay is up logs `overlay: displays changed → …`.

### Reading a failing trace

The five-stage AX filter chain (visible-children walk → role
allow-list → `supportsPress` → `insideWindow` → `dedupNearOverlaps`)
logs how many elements its last stage drops, and nothing about the
drops of the other four. To find those, compare `perch ax --tree` with
`perch ax --dump`. The lines to look for:

- `ax: de-dup M → N` — dedup dropped `M − N` elements at the same
  pixel (only with `PERCH_DEBUG`).
- `ax: front=<bundle>` — frontmost app at enumerate time (only with
  `PERCH_DEBUG`).
- `ax: no frontmost app` — perch saw nothing; usually loginwindow
  during a transition (only with `PERCH_DEBUG`).
- `ax: no focused window for <bundle>` — AX returned no window, so
  there is no `bounds` or `enumerated` line (only with `PERCH_DEBUG`).
- `ax: enumerated 0 hint(s)` — no element passed the filters. Most
  often: every one was outside the `filter=` rect, or none supported
  `kAXPressAction`.

## The dev script

`./run.sh` collapses the "edit Swift → rebuild → relaunch → tail
log" cycle into one command. The default is the dev loop because
end users `brew install` instead of running this script —
optimising the bare invocation for the daily contributor flow:

```sh
./run.sh                   # Perch-dev.app + tail log (default)
./run.sh --no-tail         # same, skip the tail
./run.sh --release         # Perch.app, single launch, no tail
                           #   (pre-publish verification)
```

Both bundles hold the same release build. The dev bundle
(`Perch-dev.app` / `com.perch.perch.dev`) keeps its own TCC grant
alongside any brew-installed `Perch.app` — both can coexist. The
launched app inherits `PERCH_DEBUG=1`, so the `log.debug` lines land
in the log too.

## See also

- [troubleshooting.md](troubleshooting.md) — common bug
  signatures + the fix that landed them
- [architecture.md](architecture.md) — what the diagnostic
  fields mean structurally (filter chain, multi-screen,
  Y-flip)
- [CLAUDE.md](../CLAUDE.md) — non-obvious constraints (read
  before editing)
