// Typed view over the user's `~/.config/perch/config.toml`. The
// app only ever READS this file — no auto-generation, no runtime
// override persistence (same policy as stroke / facet).
//
// The config is grouped into sub-structs (`hotkey`, `overlay`,
// `effect`, …) that match the TOML section layout 1:1, so that no
// initializer has an argument list long enough to mix up. Every
// property is a `var`, because `configSpec` decodes into them by
// key path (PerchConfig+Spec.swift).

import ConfigSchema
import CoreGraphics
import Foundation
import Glob
import Palette

/// `[hotkey]` — activation + cancel binding.
public struct HotkeyConfig: Sendable, Equatable {
    /// Global hotkey that activates hint mode. Default `shift+space`.
    public var active: HotkeyCombo

    /// Key that dismisses an active overlay (single key, no
    /// modifiers). Default `"esc"`; a name that is no key means esc.
    public var cancel: String

    public init(active: HotkeyCombo, cancel: String) {
        self.active = active
        self.cancel = cancel
    }
}

/// `[labels]` — label alphabet + assignment priority.
public struct LabelsConfig: Sendable, Equatable {
    public var alphabet: String
    /// When more elements exist than first-tier letters, assign the
    /// easiest keys to the elements closest to screen center.
    public var prioritiseCenter: Bool

    public init(alphabet: String, prioritiseCenter: Bool) {
        self.alphabet = alphabet
        self.prioritiseCenter = prioritiseCenter
    }
}

/// `[overlay]` — pill rendering knobs (theme + shape + font + a few
/// behaviour flags that affect the overlay specifically).
public struct OverlayConfig: Sendable, Equatable {

    /// Canonical theme name (sill `canonicalThemeNames`, validated +
    /// `random`-resolved at parse). Picks pill bg / accent / text /
    /// font in one knob. Default `"system"` keeps the historical
    /// adaptive look (`NSColor.controlAccentColor` + dark pill tint).
    /// When a `[overlay.themes.<name>]` custom palette is selected this
    /// stays `"system"` and `customThemeName` carries the name.
    public var theme: String

    /// Accent override. When set to anything other than `"system"`,
    /// wins over the theme's accent — lets users mix a body theme
    /// with a personal highlight.
    public var accent: String

    /// Pill geometry: `.pill` / `.square` / `.circle` / `.underline`
    /// / `.tag`. Orthogonal to `theme`.
    public var pillShape: PillShape

    /// Pill label font size (pt). Clamped 8..32.
    public var fontSize: Double

    /// `true` to layer a frosted-glass `NSVisualEffectView` under
    /// the pills. `false` falls back to solid dark fill.
    public var blurEnabled: Bool

    /// Global motion kill-switch — when `false`, every effect
    /// driver collapses to its instant baseline.
    public var animEnabled: Bool

    /// Show AX-bound keyboard shortcut annotations on `overlay --menu` pills.
    public var showShortcuts: Bool

    /// User-defined palettes from `[overlay.themes.<name>]` sections,
    /// each a full sill `ThemeSpec` (pill-bg → `bg`, accent, text,
    /// miss → `error`, pill-bg-alpha → `bgAlpha`, font). Keyed by the
    /// section name (e.g. `"my-theme"`). When `[overlay].theme =
    /// "<name>"` matches a key here, the custom palette wins over the
    /// built-in catalog.
    ///
    /// Example:
    /// ```toml
    /// [overlay.themes.my-theme]
    /// pill-bg = "#1a1a1a"
    /// accent  = "#ff8800"
    /// text    = "#ffffff"
    /// font    = "rounded"
    ///
    /// [overlay]
    /// theme = "my-theme"
    /// ```
    public var customPalettes: [String: ThemeSpec]

    /// When `[overlay].theme` matches a `[overlay.themes.<name>]`
    /// section, this is the name; otherwise nil. The resolver
    /// checks this before the built-in catalog.
    public var customThemeName: String?

    /// Hold-to-peek key. Empty = disabled.
    public var peekKey: String

    /// What the modifier-badge corner annotation shows when a
    /// modifier is held during hint mode. `.off` (default) skips
    /// the badge; `.glyph` shows `⌃⌥⇧⌘`; `.action` shows glyph +
    /// action verb (e.g. `⌘ Copy`).
    public var modifierBadge: ModifierBadgeStyle

    public init(
        theme: String, accent: String, pillShape: PillShape,
        fontSize: Double, blurEnabled: Bool, animEnabled: Bool,
        showShortcuts: Bool, peekKey: String,
        modifierBadge: ModifierBadgeStyle,
        customPalettes: [String: ThemeSpec] = [:],
        customThemeName: String? = nil
    ) {
        self.theme = theme
        self.accent = accent
        self.pillShape = pillShape
        self.fontSize = fontSize
        self.blurEnabled = blurEnabled
        self.animEnabled = animEnabled
        self.showShortcuts = showShortcuts
        self.peekKey = peekKey
        self.modifierBadge = modifierBadge
        self.customPalettes = customPalettes
        self.customThemeName = customThemeName
    }
}

/// `[overlay.effect]` — animations for the four directions
/// (appear / match / unmatch / narrow) plus shared knobs.
public struct EffectConfig: Sendable, Equatable {

    /// Entrance animation when the overlay appears.
    public var appear: AppearEffect

    /// Animation on the winning pill at resolve.
    public var match: MatchEffect

    /// Layered animation on the 200ms red flash for a missed key.
    public var unmatch: UnmatchEffect

    /// Per-pill exit animation when typed-prefix filters a pill out.
    public var narrow: MatchEffect

    /// Spatial magnitude scaler (subtle / normal / bold / wild).
    public var intensity: EffectIntensity

    /// Multiplier on every duration. Clamped 0.1..5.0.
    public var durationScale: Double

    public init(
        appear: AppearEffect, match: MatchEffect,
        unmatch: UnmatchEffect, narrow: MatchEffect,
        intensity: EffectIntensity, durationScale: Double
    ) {
        self.appear = appear
        self.match = match
        self.unmatch = unmatch
        self.narrow = narrow
        self.intensity = intensity
        self.durationScale = durationScale
    }
}

/// `[overlay.border]` — neon-border preset around each pill.
public struct BorderConfig: Sendable, Equatable {
    public var effect: BorderEffect
    /// NSShadow bloom under the stroke.
    public var glow: Bool
    /// Line width in points. Clamped 0.5..30.
    public var width: Double
    /// Hue rotation period in seconds. Clamped 0..120 (0 locks color).
    public var cycleSeconds: Double

    public init(
        effect: BorderEffect, glow: Bool, width: Double,
        cycleSeconds: Double
    ) {
        self.effect = effect
        self.glow = glow
        self.width = width
        self.cycleSeconds = cycleSeconds
    }
}

/// `[overlay.sound]` — audio feedback. `match` / `unmatch` /
/// `activate` accept either a macOS system-sound name OR a file
/// path (tilde-expanded). Empty (`""`) silences.
public struct SoundConfig: Sendable, Equatable {
    public var match: String
    public var unmatch: String
    public var activate: String
    /// Master volume 0..1.
    public var volume: Double

    public init(
        match: String, unmatch: String, activate: String,
        volume: Double
    ) {
        self.match = match
        self.unmatch = unmatch
        self.activate = activate
        self.volume = volume
    }
}

/// `[behavior]` — AX walk + dispatch behaviour.
public struct BehaviorConfig: Sendable, Equatable {
    public var autoClickOnUnique: Bool
    public var roles: [String]
    /// `[behavior.web].roles`, nil when the file does not set it. Read it
    /// through `effectiveWebRoles`.
    public var webRoles: [String]?
    /// Bundle-id globs of the apps to ignore. Read it through `excludes`.
    public var excludeApps: [String]
    /// Min frame size for an element to be labeled. Clamped >= 0.
    public var minSize: Double
    /// Per-bundle-id overrides — only the keys explicitly set in
    /// the section apply; missing keys fall through to the global.
    public var perApp: [String: BehaviorOverrides]

    public init(
        autoClickOnUnique: Bool, roles: [String],
        webRoles: [String]?, excludeApps: [String],
        minSize: Double, perApp: [String: BehaviorOverrides]
    ) {
        self.autoClickOnUnique = autoClickOnUnique
        self.roles = roles
        self.webRoles = webRoles
        self.excludeApps = excludeApps
        self.minSize = minSize
        self.perApp = perApp
    }

    /// True when a glob of `[exclude].apps` matches `bundleID`.
    public func excludes(_ bundleID: String) -> Bool {
        excludeApps.contains { globMatch(bundleID, pattern: $0) }
    }

    /// Role allow-list used inside an `AXWebArea` subtree: `roles` when the
    /// web has no list of its own.
    public var effectiveWebRoles: [String] { webRoles ?? roles }

    /// Effective `roles` allow-list for `bundleID`.
    public func effectiveRoles(for bundleID: String?) -> [String] {
        guard let bid = bundleID,
              let o = perApp[bid],
              let r = o.roles else { return roles }
        return r
    }

    /// Effective `min-size` floor for `bundleID`.
    public func effectiveMinSize(for bundleID: String?) -> Double {
        guard let bid = bundleID,
              let o = perApp[bid],
              let m = o.minSize else { return minSize }
        return m
    }

    /// Effective `auto-click-on-unique` for `bundleID`.
    public func effectiveAutoClickOnUnique(for bundleID: String?) -> Bool {
        guard let bid = bundleID,
              let o = perApp[bid],
              let b = o.autoClickOnUnique else { return autoClickOnUnique }
        return b
    }
}

/// Effect-channel resolvers — per-app `[behavior."<bundle>"]` keys
/// (e.g. `match-effect = "off"`) win over the global
/// `[overlay.effect]` defaults. Stored on `BehaviorConfig` so the
/// adapter only carries one config snapshot.
extension BehaviorConfig {
    public func effectiveAppearEffect(
        for bundleID: String?, fallback: AppearEffect
    ) -> AppearEffect {
        guard let bid = bundleID,
              let e = perApp[bid]?.appearEffect else { return fallback }
        return e
    }

    public func effectiveMatchEffect(
        for bundleID: String?, fallback: MatchEffect
    ) -> MatchEffect {
        guard let bid = bundleID,
              let e = perApp[bid]?.matchEffect else { return fallback }
        return e
    }

    public func effectiveUnmatchEffect(
        for bundleID: String?, fallback: UnmatchEffect
    ) -> UnmatchEffect {
        guard let bid = bundleID,
              let e = perApp[bid]?.unmatchEffect else { return fallback }
        return e
    }

    public func effectiveNarrowEffect(
        for bundleID: String?, fallback: MatchEffect
    ) -> MatchEffect {
        guard let bid = bundleID,
              let e = perApp[bid]?.narrowEffect else { return fallback }
        return e
    }
}

/// `[regional]` — frame floor for regional-mode container labeling.
public struct RegionalConfig: Sendable, Equatable {
    public var minWidth: Double
    public var minHeight: Double

    public init(minWidth: Double, minHeight: Double) {
        self.minWidth = minWidth
        self.minHeight = minHeight
    }
}

/// `[grid]` — single-pass + recursive grid density + nested grid.
public struct GridConfig: Sendable, Equatable {
    public var cols: Int
    public var rows: Int
    /// `overlay --rgrid` cells per axis at each drill level. Smaller than
    /// `cols`/`rows` so the recursive case picks with single-letter
    /// labels per level.
    public var recursiveCols: Int
    public var recursiveRows: Int
    /// `,g` chord falls back to AXPress for elements smaller than
    /// this floor (subdividing a button with another grid is
    /// meaningless).
    public var nestMinSize: Double
    /// Max recursive drill depth. Clamped 1..10.
    public var maxDepth: Int

    public init(
        cols: Int, rows: Int, recursiveCols: Int, recursiveRows: Int,
        nestMinSize: Double, maxDepth: Int
    ) {
        self.cols = cols
        self.rows = rows
        self.recursiveCols = recursiveCols
        self.recursiveRows = recursiveRows
        self.nestMinSize = nestMinSize
        self.maxDepth = maxDepth
    }
}

/// `[chord]` — chord-suffix action mode (#57).
public struct ChordConfig: Sendable, Equatable {
    /// Leader char (single lowercase). Empty disables chord mode.
    public var leader: String
    public var timeoutMs: Double

    public init(leader: String, timeoutMs: Double) {
        self.leader = leader
        self.timeoutMs = timeoutMs
    }
}

/// `[search.synonyms]` — fuzzy-match expansion table for search /
/// menu / windows / emoji.
public struct SearchConfig: Sendable, Equatable {
    public var synonyms: [String: [String]]

    public init(synonyms: [String: [String]]) {
        self.synonyms = synonyms
    }
}

/// Per-bundle-id partial override of the `[behavior]` section. Every
/// field is optional: only the keys the user explicitly set in
/// `[behavior."com.foo.bar"]` are non-nil; missing keys fall through
/// to the global value at resolve time.
///
/// Includes effect-kind overrides (`appear-effect` / `match-effect` /
/// `unmatch-effect` / `narrow-effect`) so users can tame the
/// "wild + fireworks" preset per app — e.g. silence all effects
/// inside Figma but keep them globally.
public struct BehaviorOverrides: Sendable, Equatable {
    public var roles: [String]?
    public var minSize: Double?
    public var autoClickOnUnique: Bool?
    public var appearEffect: AppearEffect?
    public var matchEffect: MatchEffect?
    public var unmatchEffect: UnmatchEffect?
    public var narrowEffect: MatchEffect?

    public init(
        roles: [String]? = nil,
        minSize: Double? = nil,
        autoClickOnUnique: Bool? = nil,
        appearEffect: AppearEffect? = nil,
        matchEffect: MatchEffect? = nil,
        unmatchEffect: UnmatchEffect? = nil,
        narrowEffect: MatchEffect? = nil
    ) {
        self.roles = roles
        self.minSize = minSize
        self.autoClickOnUnique = autoClickOnUnique
        self.appearEffect = appearEffect
        self.matchEffect = matchEffect
        self.unmatchEffect = unmatchEffect
        self.narrowEffect = narrowEffect
    }
}

public struct PerchConfig: Sendable, Equatable {

    public var hotkey: HotkeyConfig
    public var labels: LabelsConfig
    public var overlay: OverlayConfig
    public var effect: EffectConfig
    public var border: BorderConfig
    public var sound: SoundConfig
    public var behavior: BehaviorConfig
    public var regional: RegionalConfig
    public var grid: GridConfig
    public var chord: ChordConfig
    public var search: SearchConfig

    public init(
        hotkey: HotkeyConfig, labels: LabelsConfig,
        overlay: OverlayConfig, effect: EffectConfig,
        border: BorderConfig, sound: SoundConfig,
        behavior: BehaviorConfig, regional: RegionalConfig,
        grid: GridConfig, chord: ChordConfig, search: SearchConfig
    ) {
        self.hotkey = hotkey
        self.labels = labels
        self.overlay = overlay
        self.effect = effect
        self.border = border
        self.sound = sound
        self.behavior = behavior
        self.regional = regional
        self.grid = grid
        self.chord = chord
        self.search = search
    }

    /// This config with the theme that `selection` names, nil when no theme
    /// has the name. `[overlay].theme` and `overlay --theme` both end here.
    func withTheme(_ selection: ThemeSelection) -> PerchConfig? {
        var copy = self
        switch selection {
        case .builtin(let name):
            (copy.overlay.theme, copy.overlay.customThemeName) = (name, nil)
        case .custom(let name):
            (copy.overlay.theme, copy.overlay.customThemeName) = ("system", name)
        case .unknown:
            return nil
        }
        return copy
    }

    /// This config with `random` rolled to one kind in the two effects that
    /// last for a whole activation: `[overlay.effect].appear`, its per-app
    /// overrides included, and `[overlay.border].effect`. `match`, `unmatch`
    /// and `narrow` keep `random`, because each is rolled when it plays.
    public func rolledForActivation() -> PerchConfig {
        var copy = self
        copy.effect.appear = effect.appear.resolvingRandom()
        copy.border.effect = border.effect.resolvingRandom()
        copy.behavior.perApp = behavior.perApp.mapValues { app in
            var app = app
            app.appearEffect = app.appearEffect?.resolvingRandom()
            return app
        }
        return copy
    }

    /// The user's config.toml. sill's `ConfigFile` reads it, decodes and
    /// checks it by `configSpec`, and writes the schema for the editor beside
    /// it. Computed, because a spec holds closures and is not `Sendable`.
    public static var file: ConfigFile<PerchConfig> {
        ConfigFile("~/.config/perch/config.toml", seed: .default, spec: configSpec)
    }

    /// What the user should know about a config that is valid: a setting that
    /// does something other than what it says.
    public var notes: [String] {
        // `OverlayScene.narrow` draws the particle kinds as a fade.
        guard effect.narrow == .fireworks || effect.narrow == .confetti else { return [] }
        return ["overlay.effect.narrow: \"\(effect.narrow.rawValue)\" is drawn as "
                + "\"fade\", because a burst for each pill that leaves would put "
                + "hundreds of particles on the screen at once"]
    }

    public static let defaultHotkey = HotkeyCombo(
        modifiers: .shift, key: "space")
    public static let defaultCancelKey = "esc"
    public static let defaultAlphabet = "asdfjklghqweruiopzxcvbnm"
    public static let defaultRoles = [
        "Button", "MenuItem", "MenuButton", "CheckBox",
        "RadioButton", "PopUpButton", "Link", "TabGroup",
        "Tab", "TextField", "SearchField",
    ]

    /// Built-in defaults — what perch does when no config file exists.
    public static let `default` = PerchConfig(
        hotkey: HotkeyConfig(
            active: defaultHotkey, cancel: defaultCancelKey),
        labels: LabelsConfig(
            alphabet: defaultAlphabet, prioritiseCenter: true),
        overlay: OverlayConfig(
            theme: "system", accent: "system", pillShape: .pill,
            fontSize: 15, blurEnabled: true, animEnabled: true,
            showShortcuts: true, peekKey: "space",
            modifierBadge: .off),
        effect: EffectConfig(
            appear: .pop, match: .off, unmatch: .off,
            narrow: .off, intensity: .normal, durationScale: 1.0),
        border: BorderConfig(
            effect: .off, glow: true, width: 1.5, cycleSeconds: 3.0),
        sound: SoundConfig(
            match: "", unmatch: "", activate: "", volume: 0.5),
        behavior: BehaviorConfig(
            autoClickOnUnique: true, roles: defaultRoles,
            webRoles: nil, excludeApps: [], minSize: 6,
            perApp: [:]),
        regional: RegionalConfig(minWidth: 200, minHeight: 100),
        grid: GridConfig(
            cols: 12, rows: 8, recursiveCols: 3, recursiveRows: 3,
            nestMinSize: 100, maxDepth: 3),
        chord: ChordConfig(leader: "", timeoutMs: 600),
        search: SearchConfig(synonyms: [:]))
}
