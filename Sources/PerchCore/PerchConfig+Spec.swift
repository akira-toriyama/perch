// PerchConfig+Spec — the ONE declaration of `config.toml`. sill's `ConfigSchema`
// decodes the file into `PerchConfig` by it, reports what is wrong with the file,
// and emits the JSON Schema that taplo uses in the editor (`perch config
// --emit-schema`), so a key cannot be in one of the three and missing from
// another. `ConfigSchemaDriftTests` holds the committed `config.schema.json` to it.
//
// The rules of every key are sill's (its `FieldBuilders.swift`): a number out of
// range stops at the nearest bound, a value the key cannot hold keeps the default,
// and each such correction is one message of `ConfigLoad`. A `parse:` or a `finish`
// here reports through the same list, so nothing in this file writes to the log.
//
// The domains come from where the names live: sill's `canonicalThemeNames` and
// `EffectIntensity`, and perch's own enums in Theme.swift. The defaults come from
// `PerchConfig.default`.

import ConfigSchema
import Foundation
import Palette

private let defaults = PerchConfig.default

extension PerchConfig {

    private typealias Section = ConfigSchema.Section<PerchConfig>
    private typealias Field = ConfigSchema.Field<PerchConfig>

    /// Each section is an expression of its own: one array literal with all these
    /// closures is more than the type checker takes ("unable to type-check in
    /// reasonable time").
    static var configSpec: ConfigSchema.Spec<PerchConfig> {
        ConfigSchema.Spec(title: "perch config.toml", sections: [
            hotkeySection, labelsSection,
            // The palettes come first: `[overlay].theme` can name one of them.
            overlayThemesSection, overlaySection,
            overlayEffectSection, overlayBorderSection, overlaySoundSection,
            excludeSection, behaviorSection, behaviorWebSection,
            behaviorPerAppSection, regionalSection, gridSection, chordSection,
            searchSynonymsSection,
        ])
    }

    private static var hotkeySection: Section {
        .init("hotkey", doc: "Activation + cancel binding.", fields: [
            .string("active", \.hotkey.active,
                default: "\(defaults.hotkey.active)",
                doc: "Global hotkey that activates hint mode. "
                   + "Modifiers shift|ctrl|alt|cmd joined with `+`, "
                   + "then a key (e.g. \"shift+space\", \"ctrl+alt+j\").",
                parse: HotkeyCombo.parse)
                .hint { _ in "write shift, ctrl, alt or cmd and then a key, joined with `+`" },
            .string("cancel", \.hotkey.cancel,
                default: defaults.hotkey.cancel,
                doc: "Key that dismisses an active overlay (single key, "
                   + "no modifiers). Unknown names fall back to esc.",
                parse: { name in
                    let key = lowercaseTrimmed(name)
                    return key.isEmpty ? nil : key
                })
                .hint { _ in "write the name of a key" },
        ])
    }

    private static var labelsSection: Section {
        .init("labels", doc: "Label alphabet + assignment priority.", fields: [
            .string("alphabet", \.labels.alphabet,
                default: defaults.labels.alphabet,
                doc: "Characters used to label elements, in priority "
                   + "order. De-duplicated, non-letters dropped, "
                   + "lowercased; empty after cleaning = default.",
                parse: parseAlphabet)
                .hint { _ in "it has no letters" },
            .bool("prioritise-center", \.labels.prioritiseCenter,
                default: defaults.labels.prioritiseCenter,
                doc: "Assign the easiest keys to elements closest to "
                   + "screen center when elements outnumber first-tier "
                   + "letters."),
        ])
    }

    private static var overlayThemesSection: Section {
        // Strict TOML has no room for `[overlay.theme.<name>]`: `theme` is the
        // key that selects one, and cannot be a table too.
        let palette = ConfigSchema.Table<ThemeSpec>(
            doc: "One user palette; every key optional with a per-key default.",
            fields: [
                .string("pill-bg", \.background,
                    doc: "Pill body colour token (named / #rgb / #rrggbb "
                       + "/ #rrggbbaa). Default black.",
                    parse: parseColor).hint(colorHint),
                .string("accent", \.primary, default: "white",
                    doc: "Border / matched glow / prefix colour token. "
                       + "Default white.",
                    parse: parseColor).hint(colorHint),
                .string("text", \.foreground, default: "white",
                    doc: "Unrolled label colour token. Default white.",
                    parse: parseColor).hint(colorHint),
                .string("miss", \.error, default: "#ef4444",
                    doc: "Red-flash override colour token.",
                    parse: parseColor).hint(colorHint),
                .number("pill-bg-alpha", \.backgroundAlpha, min: 0, max: 1,
                    doc: "Pill translucency 0..1 — lower = more frost "
                       + "shows. Default 0.55."),
                .string("font", \.font, domain: fonts.map(\.key), default: "mono",
                    doc: "Pill font family. Default mono.",
                    parse: { name in
                        let name = lowercaseTrimmed(name)
                        return fonts.first { $0.key == name }?.value
                    }),
            ])
        let seed = ThemeSpec(
            background: HexColor(0x000000), foreground: HexColor(0xFFFFFF),
            muted: HexColor(0xFFFFFF), primary: HexColor(0xFFFFFF),
            font: .mono, error: HexColor(0xEF4444), backgroundAlpha: 0.55)
        return .tables("overlay.themes", \.overlay.customPalettes, seed: seed,
            doc: "`[overlay.themes.<name>]` user-defined palettes — set "
               + "`[overlay].theme = \"<name>\"` to select one. Keys: "
               + "pill-bg / accent / text / miss (colour tokens), "
               + "pill-bg-alpha (0..1), font (mono / rounded / system / "
               + "menu). Names shadowing a built-in are ignored.",
            table: palette
        ) { palette, entry in
            let name = entry.name.lowercased()
            guard !canonicalThemeNames.contains(name) else {
                entry.report("a built-in theme has this name, so no `theme` "
                             + "could select the palette; give it another name")
                return nil
            }
            var palette = palette
            palette.muted = palette.foreground   // a pill has no muted text
            return (name, palette)
        }
    }

    private static var overlaySection: Section {
        let fields: [Field] = [
            // The one key that reads another: a name can be a built-in theme or
            // a palette of this file, so `apply` looks at the decoded palettes.
            // It has no domain, because an enum in the schema would mark the
            // name of a palette as wrong.
            Field(key: "theme", kind: .scalar(.string),
                apply: { config, value in
                    let selection = ThemeSelection(
                        value.asString ?? "",
                        customPalettes: config.overlay.customPalettes)
                    guard let themed = config.withTheme(selection) else { return false }
                    config = themed
                    return true
                },
                def: .string(defaults.overlay.theme),
                doc: "Pill color/typography theme. A sill catalog name "
                   + "(terminal / dracula / github-dark / … / system / "
                   + "random) OR a [overlay.themes.<name>] custom palette "
                   + "name. Unknown clamps to \"system\".")
                .hint { name in
                    themeNameHint(name)
                        ?? "no built-in theme or [overlay.themes.<name>] palette has this name"
                },
            .string("accent", \.overlay.accent,
                default: defaults.overlay.accent,
                doc: "Accent override layered over the theme. \"system\" "
                   + "(default) keeps the theme accent; a sill colour "
                   + "token (named / #rgb / #rrggbb / #rrggbbaa) overrides "
                   + "it. Unrecognised falls back to \"system\".",
                parse: parseAccent)
                .hint { _ in "write \"system\", " + colorForms },
            .enumeration("pill-shape", \.overlay.pillShape,
                default: defaults.overlay.pillShape,
                doc: "Pill geometry: pill / square / circle / underline / "
                   + "tag. Unknown clamps to \"pill\"."),
            .number("font-size", \.overlay.fontSize, min: 8, max: 32,
                default: defaults.overlay.fontSize,
                doc: "Pill label font size (pt). Clamped 8..32."),
            .bool("blur-enabled", \.overlay.blurEnabled,
                default: defaults.overlay.blurEnabled,
                doc: "Frosted-glass blur under the pills; false = a flat, "
                   + "less transparent fill."),
            .bool("anim-enabled", \.overlay.animEnabled,
                default: defaults.overlay.animEnabled,
                doc: "Global motion kill-switch — false collapses every "
                   + "effect to its instant baseline."),
            .bool("shortcut-badge", \.overlay.showShortcuts,
                default: defaults.overlay.showShortcuts,
                doc: "Show AX-bound keyboard-shortcut annotations on "
                   + "overlay --menu pills."),
            .string("peek-key", \.overlay.peekKey,
                default: defaults.overlay.peekKey,
                doc: "Hold-to-peek key (trimmed + lowercased). Empty "
                   + "disables; unknown names disable silently.",
                parse: lowercaseTrimmed),
            .string("show-modifier-badge", \.overlay.modifierBadge,
                domain: ModifierBadgeStyle.acceptedSpellings,
                default: defaults.overlay.modifierBadge.rawValue,
                doc: "Modifier-badge corner annotation: off / glyph / "
                   + "action. The quoted bool spellings map to glyph / off.",
                parse: ModifierBadgeStyle.parse),
        ]
        return .init("overlay", doc: "Pill rendering knobs (theme + shape + "
            + "font + a few overlay behaviour flags).", fields: fields)
    }

    private static var overlayEffectSection: Section {
        .init("overlay.effect", doc: "Hint-flow animations (appear / "
            + "match / unmatch / narrow) plus shared knobs.", fields: [
            .enumeration("appear", \.effect.appear,
                default: defaults.effect.appear,
                doc: "Entrance animation as the overlay appears: off / "
                   + "pop / cascade / fade-in / drop-in / bloom / random."),
            .enumeration("match", \.effect.match,
                default: defaults.effect.match,
                doc: "Animation on the winning pill at resolve. Unknown "
                   + "clamps to \"off\"."),
            .enumeration("unmatch", \.effect.unmatch,
                default: defaults.effect.unmatch,
                doc: "Animation layered on the 200ms red flash for a "
                   + "missed key. Unknown clamps to \"off\"."),
            .enumeration("narrow", \.effect.narrow,
                default: defaults.effect.narrow,
                doc: "Per-pill exit animation when a typed prefix filters "
                   + "a pill out. fireworks/confetti downgrade to fade at "
                   + "runtime."),
            .enumeration("intensity", \.effect.intensity,
                default: defaults.effect.intensity,
                doc: "Spatial magnitude scaler: subtle / normal / bold / "
                   + "wild (does not lengthen duration)."),
            .number("duration-scale", \.effect.durationScale, min: 0.1, max: 5.0,
                default: defaults.effect.durationScale,
                doc: "Multiplier on every animation duration. Clamped 0.1..5.0."),
        ])
    }

    private static var overlayBorderSection: Section {
        .init("overlay.border", doc: "Neon-border preset around each pill.", fields: [
            .enumeration("effect", \.border.effect,
                default: defaults.border.effect,
                doc: "Border preset: off / neon / cyber / vapor / kawaii / "
                   + "rainbow / random."),
            .bool("glow", \.border.glow,
                default: defaults.border.glow,
                doc: "Soft bloom around the border (the neon-tube feel)."),
            .number("width", \.border.width, min: 0.5, max: 30,
                default: defaults.border.width,
                doc: "Border line width (pt). Clamped 0.5..30."),
            .number("color-cycle-seconds", \.border.cycleSeconds, min: 0, max: 120,
                default: defaults.border.cycleSeconds,
                doc: "Seconds for one turn of the border's colors, at least 1. "
                   + "Clamped 0..120 (0 holds one color)."),
        ])
    }

    private static var overlaySoundSection: Section {
        .init("overlay.sound", doc: "Audio feedback. match / unmatch / "
            + "activate take a macOS system-sound name OR a file path "
            + "(tilde-expanded); empty silences.", fields: [
            .string("match", \.sound.match,
                default: defaults.sound.match,
                doc: "Sound on hint resolve (system-sound name or path)."),
            .string("unmatch", \.sound.unmatch,
                default: defaults.sound.unmatch,
                doc: "Sound on a missed keypress."),
            .string("activate", \.sound.activate,
                default: defaults.sound.activate,
                doc: "Sound when hint mode activates."),
            .number("volume", \.sound.volume, min: 0, max: 1,
                default: defaults.sound.volume,
                doc: "Master volume 0..1."),
        ])
    }

    private static var excludeSection: Section {
        .init("exclude", doc: "Bundle IDs perch never activates over.", fields: [
            .strings("apps", \.behavior.excludeApps,
                default: defaults.behavior.excludeApps,
                doc: "Bundle-id globs (`*` / `?`) perch ignores; `[]` = "
                   + "none."),
        ])
    }

    private static var behaviorSection: Section {
        .init("behavior", doc: "AX walk + dispatch behaviour.", fields: [
            .bool("auto-click-on-unique", \.behavior.autoClickOnUnique,
                default: defaults.behavior.autoClickOnUnique,
                doc: "Auto-click when one candidate remains after partial "
                   + "input."),
            .strings("roles", \.behavior.roles,
                default: defaults.behavior.roles,
                doc: "AX roles to label (no `AX` prefix)."),
            .number("min-size", \.behavior.minSize, min: 0,
                default: defaults.behavior.minSize,
                doc: "Min frame size (pt, either axis) for an element to "
                   + "be labeled. Clamped >= 0. 0 disables."),
        ])
    }

    private static var behaviorWebSection: Section {
        .init("behavior.web", doc: "Role allow-list used inside an "
            + "AXWebArea subtree; falls back to [behavior].roles.", fields: [
            .strings("roles", \.behavior.webRoles,
                doc: "Web-context AX roles to label; unset inherits "
                   + "[behavior].roles."),
        ])
    }

    private static var behaviorPerAppSection: Section {
        let overrides = ConfigSchema.Table<BehaviorOverrides>(
            doc: "Per-app overrides — set only the keys to override; missing "
               + "keys inherit the global [behavior] / [overlay.effect] value.",
            fields: [
                .strings("roles", \.roles,
                    doc: "AX-roles allow-list override; [] allows none. "
                       + "Unset inherits [behavior].roles."),
                .number("min-size", \.minSize, min: 0,
                    doc: "Min element size (pt) override. Clamped >= 0."),
                .bool("auto-click-on-unique", \.autoClickOnUnique,
                    doc: "Auto-click-on-unique-match override."),
                .enumeration("appear-effect", \.appearEffect,
                    doc: "Entrance-animation override."),
                .enumeration("match-effect", \.matchEffect,
                    doc: "Winning-pill animation override."),
                .enumeration("unmatch-effect", \.unmatchEffect,
                    doc: "Losing-pills animation override."),
                .enumeration("narrow-effect", \.narrowEffect,
                    doc: "Narrowing-survivors animation override."),
            ])
        // No `keyPattern`: not every bundle id is reverse-DNS. A mistyped key of
        // [behavior] itself is therefore read as the name of an app, and reported
        // as "expected table" instead of as an unknown key.
        return .tables("behavior", \.behavior.perApp, seed: BehaviorOverrides(),
                       table: overrides) { app, entry in
            // A table that sets nothing is no override: `config --validate` and
            // `--doctor` count these.
            app == BehaviorOverrides() ? nil : (entry.name, app)
        }
    }

    private static var regionalSection: Section {
        .init("regional", doc: "Frame floor for regional-mode container "
            + "labeling.", fields: [
            .number("min-width", \.regional.minWidth, min: 0,
                default: defaults.regional.minWidth,
                doc: "Min container width (pt) to label. Clamped >= 0."),
            .number("min-height", \.regional.minHeight, min: 0,
                default: defaults.regional.minHeight,
                doc: "Min container height (pt) to label. Clamped >= 0."),
        ])
    }

    private static var gridSection: Section {
        .init("grid", doc: "Single-pass + recursive grid density + "
            + "nested-grid threshold.", fields: [
            .int("cols", \.grid.cols, min: 2, max: 32,
                default: defaults.grid.cols,
                doc: "Single-pass overlay --grid columns. Clamped 2..32."),
            .int("rows", \.grid.rows, min: 2, max: 32,
                default: defaults.grid.rows,
                doc: "Single-pass overlay --grid rows. Clamped 2..32."),
            .int("recursive-cols", \.grid.recursiveCols, min: 2, max: 32,
                default: defaults.grid.recursiveCols,
                doc: "overlay --rgrid columns per drill level. Clamped 2..32."),
            .int("recursive-rows", \.grid.recursiveRows, min: 2, max: 32,
                default: defaults.grid.recursiveRows,
                doc: "overlay --rgrid rows per drill level. Clamped 2..32."),
            .int("max-depth", \.grid.maxDepth, min: 1, max: 10,
                default: defaults.grid.maxDepth,
                doc: "Max recursive overlay --rgrid drill depth. Clamped 1..10."),
            .number("nest-min-size", \.grid.nestMinSize, min: 1, max: 1000,
                default: defaults.grid.nestMinSize,
                doc: "`,g` chord falls back to AXPress below this frame "
                   + "floor (pt). Clamped 1..1000."),
        ])
    }

    private static var chordSection: Section {
        .init("chord", doc: "Chord-suffix action mode (#57).", fields: [
            .string("leader", \.chord.leader,
                default: defaults.chord.leader,
                doc: "Chord leader (first char only after trim+lowercase). "
                   + "Empty (default) disables chord mode.",
                parse: { String(lowercaseTrimmed($0).prefix(1)) }),
            .number("timeout-ms", \.chord.timeoutMs, min: 0, max: 5000,
                default: defaults.chord.timeoutMs,
                doc: "Per-phase chord wait (ms). Clamped 0..5000."),
        ])
    }

    private static var searchSynonymsSection: Section {
        .map("search.synonyms", \.search.synonyms,
            doc: "`[search.synonyms]` fuzzy-match expansion table for "
               + "overlay --search / overlay --menu / overlay --windows / "
               + "overlay --emoji. Each key maps "
               + "to a string array of synonyms (bidirectional; the key "
               + "itself and empties are dropped).",
            entry: .strings("<word>", \.self,
                doc: "Synonyms for this word (bidirectional; the "
                   + "key itself and empty strings are dropped).")
        ) { synonyms, entry in
            let word = entry.name.lowercased()
            let others = synonyms.map { $0.lowercased() }
                .filter { !$0.isEmpty && $0 != word }
            return others.isEmpty ? nil : (word, others)
        }
    }
}

// MARK: - Text that needs a grammar

private let fonts: KeyValuePairs<String, FontKind> = [
    "mono": .mono, "rounded": .rounded, "system": .system, "menu": .menu,
]

private let colorForms = "a color name, #rgb, #rrggbb or #rrggbbaa"

@Sendable private func colorHint(_: String) -> String? { "write " + colorForms }

/// A sill color token without its alpha: a pill has `pill-bg-alpha` for that.
private func parseColor(_ token: String) -> HexColor? {
    parseColorToken(token).map { HexColor($0.rgb) }
}

private func parseAccent(_ token: String) -> String? {
    let token = lowercaseTrimmed(token)
    if token == "system" || token == "accent" { return "system" }
    return parseColorToken(token) != nil ? token : nil
}

/// The letters, lowercase and each once. nil when there are none, because an empty
/// alphabet labels nothing.
private func parseAlphabet(_ text: String) -> String? {
    var letters = ""
    for letter in text.lowercased() where letter.isLetter && !letters.contains(letter) {
        letters.append(letter)
    }
    return letters.isEmpty ? nil : letters
}

private func lowercaseTrimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespaces).lowercased()
}
