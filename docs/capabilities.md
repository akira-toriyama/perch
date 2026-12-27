# perch — capability table (the sill-migration baseline)

What perch does before its overlays move onto sill, so every migration step has
a fixed thing to be measured against. The rule it serves: **a migration never
removes a capability.** A row of this table leaves only by an explicit decision
of the maintainer, recorded on the row itself (what was decided, when, and why).

- **Baseline:** perch `main` `1704795` (= release `v5.1.0` + CI / docs commits),
  sill `10.4.0`.
- **How:** read from the source at that commit. §9 lists where the baseline does
  something other than the row. A row that a task proves wrong is corrected in
  that task's pull request.
- **Who reads it:** each task that replaces a surface copies the rows of that
  surface into its acceptance list. It ports the behavior into tests before it
  deletes the old implementation, and checks the rows again on the VM gate.

§1 names the code that draws each surface on `main`. The rows from §2 on describe
the baseline.

Terms follow [glossary.md](glossary.md). Two lists stay where they are
generated or enforced, and this page does not copy them: the verbs are in
`perch --help`, and every config key with its default and range is in
[config.schema.json](../config.schema.json).

## 1. Surfaces and what renders them

The "Target" column is the migration's work list; a row with "done" is on sill.
sill allows AppKit in three places only: the IME edit core, the non-activating
window shell and selectable rich text.

| Surface | Verbs | Rendered by | Target |
|---|---|---|---|
| hint pills | `--activate`, `--regional`, `--vision` | `OverlayWindow`: a sill `OverlayShell` for each display → `OverlayView` (SwiftUI): sill's `ThemedPillCanvasView` over one `ThemedBackdropView` cut to the pills | done |
| grid cells | `--grid`, `--rgrid`, chord `g` | the same `OverlayWindow`, placement `.elementCenter` | done |
| query strip and matches | `--search`, `--menu`, `--windows`, `--emoji` | `SearchWindow`: a sill `OverlayShell` on the display with the focused window → `SearchView` (SwiftUI) | done |
| particles | effect kinds `fireworks`, `confetti` | `OverlayScene.particles`, by sill's `resolveParticles` → a `Canvas` in `OverlayView` | done |
| ghosts | `[overlay.effect].narrow` | `OverlayScene.leavingPills`, by sill's `resolveExit` → a second `ThemedPillCanvasView` | done |
| none (keys only) | `--nudge`, `--drag`, `--scroll` | — | stays |

The panels of `OverlayWindow` and `SearchWindow` are configured alike:
`.borderless` + `.nonactivatingPanel`,
level `.statusBar`, clear, no shadow, click-through, on every Space, beside
full-screen apps, out of the window cycle. perch never activates and never takes
key, so the focused app keeps its caret. The displays are read again each time
a panel is shown, and `OverlayWindow` also follows them while it is up.

## 2. Hint mode, and the modes that share its overlay

| Capability | Notes |
|---|---|
| `[hotkey].active` (`shift+space`) or `overlay --activate` labels every clickable element of the frontmost app's focused window | the hotkey does not reach the app; a second press cancels |
| Labels use `[labels].alphabet`; one letter while the elements fit, else one and two letters that never share a prefix | the alphabet of length N labels at most N² elements (576 by default); the elements past that get no pill |
| `prioritise-center` gives the first letters to the elements nearest the centre of the display with the focused window | under `--vision`, of the primary display; in a grid, to the cells nearest the centre of the level. From the second level on this failed in the baseline, §9 |
| Typing narrows the pills; the typed prefix is drawn in the accent colour | Backspace removes one letter |
| `auto-click-on-unique` resolves when one candidate is left | global and per app |
| A resolved pill acts while its match effect plays, so the effect never delays the click | |
| Bare = press, Shift = right-click menu, Cmd = copy the title, Alt = focus only, Cmd+Shift = press and enter the same mode again | the modifier counts on the resolving key; Alt failed in the baseline, §9 |
| A held modifier shows a badge on every pill: glyphs, or glyphs and a verb (`⌘ Copy`, `⇧ Right`, `⌥ Focus`, `⇧⌘ Chain`) | `show-modifier-badge` |
| Holding `peek-key` (`space`) hides the panel until the key is released; the keys stay captured | not with Cmd, Alt or Shift held |
| A letter that matches no label, or a key that is not a letter, flashes the pills red for 200 ms and cancels | the key is swallowed |
| `[hotkey].cancel` (`esc`) cancels with any modifier held | |
| Ctrl with any other key cancels and reaches the app | `peek-key` peeks with Ctrl held too |
| Chord: with `[chord].leader` set, a bare resolve waits with only the winning pill shown. Leader, then `c` copy title · `o` reveal in Finder · `u` copy URL · `s` speak · `m` Cmd-click · `h` Shift-click · `d` double-click · `t` triple-click · `g` grid inside the element | the timeout, or any other key, presses; that key reaches the app; `esc` drops the press |
| `--regional` labels large containers at least `[regional].min-width` × `min-height`, pressable or not | same pills, keys and effects |
| `--vision` labels every text region that Apple Vision reads on the primary display and clicks its centre | needs Screen Recording; without it, no pill. Shift right-clicks, Alt moves the pointer only, Cmd copies nothing |
| Hints work on a secondary display | §9 has what failed there in the baseline |

## 3. The pill

Every mode of §1's first two rows draws the same pill. Checked on 2026-12-24 in a
macOS 26.5 VM with a 2x display: the pictures of `fc06c5e` and of the sill pills
side by side, for the five shapes, `font-size` 8 and 32, the themes `system`,
`rainbow` and `dracula`, an `accent`, four neon borders, the blur off, and the
right edge of the screen.

| Part | Look |
|---|---|
| Size | the width of the label's text + 12 pt on the left and right; the height of the font's bounding box + 9 pt above and below (at 15 pt, SF Mono has a 23 pt box and a 19 pt text line); `font-size` 8–32 pt, semibold, upper case |
| Place | hint: the pill's top-left on the element's; grid: centred on the cell |
| Shapes | `pill` and `tag` 10 pt corners (`tag` adds a triangle pointing left), `square` 1 pt corners, `circle` for a one-letter label (else `pill`), `underline`: no body, a 2 pt accent bar |
| Fill | the theme's pill background at its opacity; `blur-enabled = false` raises the opacity by 0.45, up to 1. Miss: the miss colour at 55%, or 85% with the blur off |
| Frost | one behind-window `.hudWindow` blur under all pills, cut to their shapes (`underline`: to that of a `pill`); it follows every effect of the pills that can still be typed, at full strength until a pill is gone. The pills that `narrow` removes have none |
| Border | idle 1 pt accent at 55%; matched 2 pt accent at 95% with a 7 pt glow; miss 2 pt miss colour at 95% |
| Shadow | none is visible. The code sets one (black 35%, 8 pt blur, 2 pt down) on a stroke of 0.1% opacity, and an offscreen render of that stroke left every pixel transparent (2026-12-22) |
| Badge | 10 pt, accent, in the top-right corner |
| Neon border | `[overlay.border]`: replaces the idle border, cycles its colours in `color-cycle-seconds`, optional glow, 0.5–30 pt wide |
| Theme | the sill catalog, perch's own dark `system`, or `[overlay.themes.<name>]`; `accent` overrides any of them |

sill draws the parts with the values that `OverlayLook` gives it, because its
own defaults have another look. `OverlayLookTests` reads them back from the
pixels. Three differences from `fc06c5e` are left. Everywhere else in those
pictures, no pixel was more than 21 of 255 levels off, apart from the defects of
the baseline in §9 (the frost of three shapes, and the pills that did not turn
red on a miss):

| Part | Now |
|---|---|
| Label | up to one pixel further left. sill starts the label at its margin, where the baseline centred it in the width, which is rounded up to the whole point |
| Corners of a `tag` | sill rounds them with another curve, which shows in single pixels at the corners |
| Right and bottom borders at 1x | in some pills the idle border fills one row of pixels, where the baseline spread it over two. At 2x they are the same |

## 4. Effects

Four channels: `appear` (all pills entering), `match` (the winning pill),
`unmatch` (all pills, on the red flash) and `narrow` (each pill that the typed
prefix or the chord wait removes). `intensity` multiplies the distances, the
growth of `explode`, and the number and speed of the particles by 0.6 / 1 / 1.6
/ 2.5. `duration-scale` multiplies the times. `anim-enabled = false` turns all
of them off, the red flash included. A `[behavior."<bundle>"]` section
overrides each channel for one app.

| Kind | Channels | Motion at `normal` | Time |
|---|---|---|---|
| `pop` | appear | scale 0.85 → 1 | 0.15 s |
| `cascade` | appear | scale 0.6 → 1 and fade in, each pill 30 ms after the one before | 0.15 s per pill |
| `fade-in` | appear | opacity 0 → 1 | 0.15 s |
| `drop-in` | appear | from 40 pt above and fade in | 0.15 s |
| `bloom` | appear | scale 0.4 → 1 and fade in | 0.15 s |
| `fade` | match, unmatch, narrow | opacity 1 → 0 | 0.12 / 0.2 / 0.18 s |
| `explode` | match, narrow | scale 1 → 1.4 and fade out | 0.14 / 0.18 s |
| `shake` | unmatch | 4 pt left and right, 3 cycles, damped | 0.2 s |
| `drop`, `rise` | match, unmatch, narrow | 120 pt down / up and fade out | 0.18 / 0.2 / 0.18 s |
| `slide-left`, `slide-right` | match, unmatch, narrow | 160 pt and fade out | 0.18 / 0.2 / 0.18 s |
| `vibrate` | match, unmatch, narrow | 3 pt buzz on both axes, damped; on match and narrow, opacity 1 → 0.4 | 0.2 / 0.2 / 0.18 s |
| `fireworks`, `confetti` | match, unmatch | 14 / 18 particles per pill, at most 30 at a higher intensity, that fall and fade; `narrow` plays `fade` instead | 0.22 / 0.2 s |
| `random` | all | one of the kinds above, never `off`; `appear` picks once per activation, the others each time they play | |

Moving kinds use an ease-out cubic curve. They are drawn 60 times a second, or 30
times while more than 100 pills are up, on all displays together. A ghost keeps
its place and its label while it leaves, and is drawn above the pills; particles
are above the ghosts.

## 5. Search, menu, windows, emoji

| Capability | Notes |
|---|---|
| The candidates are read once, on entry; each key filters them in memory | `--search` the elements of hint mode · `--menu` every menu item by its path · `--windows` every window of every regular app · `--emoji` the built-in table |
| Fuzzy match: each word of the query is a subsequence of the label, in any order; `[search.synonyms]` widens a word | the best 9 are shown |
| Query strip: 🔍 and the query, centred on the display with the focused window, 24 pt from its top | `search…` while the query is empty; the baseline centred it on the union of the screens, §9 |
| `--search` puts numbered pills on the matched elements; the other three show one centred list under the strip | a label is cut at 64 characters; no label shows the role |
| The strip has the pill background with its opacity raised by 0.4 (up to 1), 12 pt corners and a 2 pt accent border. A match is filled with the accent at 85%, with 10 pt corners and a 1 pt white border at 40% | no frost, effect or badge, and `pill-shape` does not apply; a numbered pill is moved to stay 6 pt inside the display |
| `--menu` shows each item's keyboard shortcut at the right edge, with the glyphs of a macOS menu in its order (`⌃⌥⇧⌘🌐`) | `shortcut-badge`; an item whose key is an arrow, Tab or a function key shows none |
| `1`–`9` picks a match, Return the first one; a digit with no match to pick goes into the query | |
| Backspace edits; `[hotkey].cancel` leaves; Ctrl with another key leaves and reaches the app | so does a key that types no printable character |
| The modifiers of §2 apply. A window is raised and its app activated; an emoji is typed at the caret without touching the pasteboard | Cmd copies `App — Title` / the emoji |
| Input comes from the event tap, so there is no IME composition | decided 2026-12-15: it stays that way |

## 6. Grid

| Capability | Notes |
|---|---|
| `--grid`: `cols` × `rows` cells over all screens, one label each; the label clicks the cell's centre and leaves | a real mouse click: the pointer moves. The N² limit of §2 holds: 32 × 32 labels 576 of its 1024 cells |
| `--rgrid`: each label divides its cell again (`recursive-cols` × `recursive-rows`), up to `max-depth` levels | the last level clicks |
| Chord `g`: a grid inside the resolved element | an element smaller than `nest-min-size` is pressed instead |
| Bare = click, Shift = right-click, Cmd = move the pointer only, Cmd+Shift = click and enter again | re-entry failed in the baseline, §9 |
| Return clicks the centre of the current level; Backspace goes up one level, or removes a letter at the first one | |
| `peek-key`, `[hotkey].cancel` and Ctrl as in §2 | a letter that matches no label leaves without a flash; a key that is not a letter leaves and reaches the app |
| Theme, shape, font, frost, border, badge, `appear` and `narrow` as in §3 and §4 | `match` and `unmatch` do not play, and the per-app effects do not apply |

## 7. Modes with no overlay

| Mode | Keys |
|---|---|
| `--nudge` | arrows move the pointer 1 pt (Shift 10, Alt 100, Cmd to the edge); Space or Return clicks and leaves (Shift right, Cmd middle) |
| `--drag` | the same arrows; `d`, Space or Return presses the button down, a second one releases it; leaving in any way releases it |
| `--scroll` | `j` / `k` a notch, `d` / `u` or Ctrl+`d` / `u` half a screen, Ctrl+`f` / `b` a screen, `gg` / Shift+`g` the ends; a number before a motion repeats it (up to 200). The window under the pointer scrolls, whichever has the focus. The Ctrl keys failed in the baseline, §9 |

In all three `[hotkey].cancel` leaves, and any other key leaves and reaches the
app.

## 8. Behavior around the overlays

- One mode at a time: entering a mode ends the one before it. The verb of the
  mode that is up, or `overlay --cancel`, ends it. The grid of chord `g` counts
  as the mode of `--rgrid`.
- `overlay --theme NAME` overrides the theme until `daemon --reload` or
  `overlay --theme ''`, alone or before another overlay verb.
- `[overlay.sound]`: `activate`, `match` and `unmatch` each play a system sound
  or a file (`~` expands), at `volume`. Search and grid do not play `unmatch`.
- `[exclude].apps`: `--activate`, `--regional`, `--search`, `--menu` and
  `--windows` label nothing in these apps.
- `[behavior."<bundle>"]` overrides `roles`, `min-size`, `auto-click-on-unique`
  and the four effects for one app; `[behavior.web].roles` applies inside web
  areas.
- Chromium and Electron renderers are woken when their app activates, and an app
  found to hold a web area is treated like them until perch quits.
- Saving `config.toml` reloads it once, for an atomic replace and an in-place
  write alike. A number out of range stops at the nearest bound, and any other
  value that a key cannot hold leaves the key at its default. A file that is not
  TOML is refused as a whole. (Decided on 2026-12-15 for every app that decodes
  with sill. The baseline put some numbers out of range back to their default and
  used the lines of a broken file that it could read. The retired spellings
  `color-cycle-ms` and `[overlay.theme.<name>]` went with it: they are not valid
  keys.)
- Runtime files and names that other tools depend on: `/tmp/perch.lock`,
  `/tmp/perch.status`, `/tmp/perch.log`, the notification
  `com.perch.app.control`, `PERCH_DEBUG`, and exit codes 0 / 1 / 2 / 3.

## 9. Known defects of the baseline

A row above states what perch is meant to do. In these cases the baseline does
something else, and the replacement follows the row. Seen on 2026-12-22 in a
macOS 26.5 VM: one display, US keyboard layout, Calculator in front, the release
build from `./package.sh`. What follows a † was read from the source and not
run. The rows about a held key, a miss and a modal alert with a `match` effect
were run on 2026-12-24 with the build of `fc06c5e`, which reads repeats as the
baseline does. The rows about two displays were run with a second, virtual
display of 1280 × 1024 pt above, below and to the left of the VM's 1024 × 768 pt
one.

| Where | What happens |
|---|---|
| hint, Alt + the label | The key arrives as the character that Option types (`å` for `a`), which matches no label, so the overlay cancels. The focus action cannot be reached this way. `KeyPress.bare` fixes it: labels, digits and motions are matched by what the key types without modifiers. |
| search modes, Shift or Alt + a digit | The digit arrives as `!` or `¡` and goes into the query. Cmd and Cmd+Shift pick the match. `KeyPress.bare` fixes it. |
| scroll, Ctrl+`d` / `u` / `f` | The mode ends without scrolling. † Ctrl+`b` too. `KeyPress.bare` and `ScrollKeys` fix it. |
| hint, Cmd+Shift with a `match` effect | The effect's end hides the overlay that was just entered again. perch still counts the mode as up, so the next `--activate` only cancels. `OverlayWindow` fixes it: an effect hides only the activation it belongs to. |
| hint, a key that matches no label | The pills do not turn red: none did in the 3 pictures taken during a miss that was stretched to a second (2026-12-24). `OverlayScene.miss` fixes it. |
| hint, Cmd+Shift, then a key while the elements are read again | The app gets the key: 3 of 3 reached Calculator (2026-12-23, with a stall of 1.2 s built in). `KeyTap.hold` fixes it: the mode that ends keeps the keys for the one that follows. |
| hint, Cmd+Shift + the label, held down | The repeats are typed into the mode that is entered again and press more elements: 4 and 7 presses in 2 s. `KeyTap` fixes it: a repeat goes where the press of its key went. |
| any mode, the key that ends it held down | The app gets the repeats: 6 and 9 of a label, 8 and 13 of Esc, each held for 1.5 s. `KeyTap` fixes it. |
| hint, a letter held down | It is typed again and again, so `g` held for 1 s presses the element `gg`. `HintKeys` and `GridKeys` fix it: a held key is one press. |
| the hotkey held down | The first repeat ends the mode, so no overlay stays up (2 of 2 tries). `KeyTap` fixes it: the mode gets no repeat of a key whose press it did not get. |
| hint, `overlay --activate` while the pills are red after a miss | It only cancels. `HintMode.isOver` fixes it: the mode is over at the miss, so the verb enters it again. |
| chord wait, then `overlay --cancel` | The wait survives the cancel. The first key of the next activation presses the element of the cancelled one. † The wait ends when `timeout-ms` runs out; in an activation that is up then, the timeout presses that element too. `HintMode` fixes it: the wait ends with its activation. |
| `--theme NAME`, then a grid or search verb | The overlay keeps the theme of the config file, with all six verbs. `LiveConfig` fixes it: every mode is given the config with the override. |
| `--theme NAME` and a verb in one command | The theme arrives, and the verb often does not, so no mode opens (2 of 2 tries). The CLI posts two notifications and exits at once. Two commands work. `ControlRequest` fixes it: one notification carries both. |
| drag, released with Alt, Shift or Cmd held | The app sees the release, but `CGEventSource.buttonState` of the combined session says that the button is down, until the next click. `KeyTap` fixes it: the mode answers a key after the callback of the tap has returned. |
| any mode, keys typed while perch's main thread is busy for more than about a second | The app gets them: Backspace and Esc cleared Calculator's display in 9 of 9 tries, three each in hint, grid and search mode (2026-12-23, with a stall of 3 s built in). `KeyTap` fixes it: its callback runs on a thread of its own. |
| hint, a label whose press opens a modal alert | The press blocks perch for 1.5 s, and the first key typed into the alert is lost (3 of 3 tries, 2026-12-23). `KeyTap` fixes it: once the mode has ended, a key waits only behind one that the app has not got yet. |
| hint, a label whose press opens a modal alert, with a `match` effect | perch keeps the keyboard until the press returns and the effect ends, so what the user types into the alert is lost: all three letters in 3 of 3 tries. `HintMode` fixes it: it ends before the action. |
| the click of `--grid` and `--nudge` | The app gets no click: 0 of 10 and 0 of 3 reached Calculator (2026-12-23). `KeyTap` fixes it, as it does for drag. |
| `[exclude].apps` with `*` | The pattern excludes nothing, although `config.toml` documents `*` and `?`. An exact bundle id works. `BehaviorConfig.excludes` fixes it: it matches with the glob of sill. |
| `--menu`, a shortcut with Shift or Control | The two are swapped: Log Out shows `⌃⌘Q`, and Lock Screen `⇧⌘Q`. `MenuItemText.Modifiers` fixes it: it has the bits of `AXMenuItemModifiers`. |
| `--menu`, a shortcut with the `fn` key | The key is missing: Enter Full Screen shows `F` and Fill `⌃F`, where the menu has `🌐F` and `⌃🌐F`. `MenuItemText.Modifiers.function` fixes it. |
| search modes, used many times | Some of the closed panels stay in memory: 25 after 640 activations on a calm host, 185 after 400 on a loaded one, with 206 MB in use (2026-12-27). `SearchWindow` fixes it: the daemon keeps two, which take turns. |
| `--grid`, then `--regional` | Both are up at once, and only a cancel ends the grid. `--nudge` and `--drag` stay up in the same way. `ModeSession` fixes it: perch holds one mode. |
| `--vision` twice | The second one reads the screen again and does not cancel. `--vision`, then `--activate`, only cancels. `CurrentMode` fixes it: `--vision` is a mode with its own verb. |
| `--menu`, then `--windows` | The menu list closes and the window list does not open. The same holds for `--search` with `--emoji`, and for `--grid` with `--rgrid`. † And for any two of the four search verbs. `CurrentMode` fixes it: it compares the verbs, not the class of the mode. |
| grid, a held modifier with `show-modifier-badge = "action"` | The badge names what hint mode does: `⌘ Copy`, where the grid moves the pointer. `GridClick.badgeVerb` fixes it. |
| grid, Cmd+Shift + the label | The cell is clicked and the mode ends without entering again. `ModeSession` fixes it: the mode has ended before it is entered again. |
| `--rgrid`, from the second level on | `a` is on a cell at the edge of the level, not on its middle one. † The grid of chord `g` too. `Labeler.assign` fixes it: it takes the area that is labelled, not its size alone. |
| two displays, the grid | With the second display above, below, or at the left and taller, a label moves the pointer to a place off its cell, 1024 pt off with the display above. † A second display whose top edge is level with the primary one is not affected if it is no taller. `OverlayArea` fixes it: the cells are cut from the frame in CG coordinates. |
| two displays, hints with the focused window on the second one | The top of that display gets no hint, in a strip as high as the difference between the two displays' heights: 20 of Calculator's 25 buttons are labelled. `OverlayCoords` fixes it: it converts with the height of the primary display. |
| two displays, `--vision` with the focused window on the second one | The pills are spread by the ratio of the two displays' widths, because the primary display is captured at the size of the other one. `OverlayCoords.primaryScreen` fixes it, and `VisionCoords` needs no pixel size. |
| two displays, every overlay | macOS draws the one panel on one display only, the one that holds the larger part of it. The pills of a window on the other display are not seen. With the second display above, macOS also puts the panel 768 pt too high, and with it at the left the panel of the grid 1280 pt too far left, so the pills are off by that. The clicks are not. `OverlayWindow` fixes it with a panel for each display, and `SearchWindow` with one on the display with the focused window, where every match of `--search` is. |
| `pill-shape = "underline"` with the blur on | The frost still has the shape of a pill. † Under `square` and `circle` too. `OverlayLook.outline` fixes it for the shapes with a body. An underlined label keeps that frost, because it would lie on the app with nothing behind it. |
| † `random` for `appear` and for the border | One kind is picked when the config loads and kept until the next load. With `appear-effect = "random"` for one app, every frame picks another kind. `PerchConfig.rolledForActivation` fixes both: it picks once per activation. |

## 10. Distribution paths

Both must start and pass the VM gate after the migration.

| Path | Builds | Notes |
|---|---|---|
| `brew install akira-toriyama/tap/perch` | `swift build -c release` → `Perch.app` in the keg, `perch` linked into `bin` | assembled by [the formula](../packaging/homebrew/perch.rb), not by `package.sh`; signed ad hoc |
| `./package.sh` | `Perch.app` (`com.perch.perch`) | what `./run.sh --release` and the capsule profile build |
| `./package.sh --dev` | `Perch-dev.app` (`com.perch.perch.dev`) | what `./run.sh` builds; its Accessibility grant is separate |

Neither path copies a SwiftPM resource bundle, and perch links no target that
has one: sill's `ThemeKit` and the SwiftDraw below it have none. A sill part
that needs one at run time would work in `.build` and fail in both.

## 11. How a surface is accepted

- The old view and the tests that only exercise it are deleted in the pull
  request that replaces it, after its behavior is in tests of the new one.
- The states to check are sequences, not only still frames: narrow then
  Backspace, miss then a new activation, resolve with Cmd+Shift, cancel during an
  effect and during the chord wait, reload while the overlay is up.
- Extreme inputs: 576 pills, a one-letter and a two-letter label side by side, an
  element at the screen's right edge, a 64-character menu path, an empty query,
  a query with no match, `font-size` 8 and 32.
- Two displays, with the secondary one above, below and left of the primary. In
  the VM, CoreGraphics' private `CGVirtualDisplay` class adds the second one, and
  `CGConfigureDisplayOrigin` places it.
- The VM gate of the surface is added in the same pull request. capsule's `perch`
  profile covers hint mode's activation, config and hot reload. Its `perch-keys`
  profile types the keys of hint mode, the grid and search mode, and checks after
  each one where the pills are, their colour and what the app did.
