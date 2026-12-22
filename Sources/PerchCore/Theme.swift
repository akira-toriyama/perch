// Theme bridge + pill/effect vocabulary.
//
// The STATIC palette catalog (the `terminal` / `dracula` / `gruvbox` /
// … presets, their primary / foreground / background / font) now lives
// in the shared `sill` library (plan atelier's north star: "imitate
// facet's theme" never said twice). perch consumes only sill's pure,
// AppKit-free `Palette` module — `ThemeSpec`, `paletteFor`, `FontKind`,
// `canonicalThemeNames` — and is the family's "pure twin", proving the
// pure layer is reusable by a non-facet Core.
//
// What stays perch-side here:
//   * the THEME-NAME bridge (`perchThemeSpec` / `ThemeSelection`)
//     that adapts sill's spec to perch's pill — adding the one
//     app-specific overlay sill deliberately omits: the frosted-pill
//     translucency (`perchPillAlpha`), plus perch's own dark-pill
//     `system` spec;
//   * the pill geometry (`PillShape`) and the transient hint-overlay
//     MOTION effects (`MatchEffect` / `UnmatchEffect` / `AppearEffect`)
//     and the modifier-badge style — perch-specific pill choreography
//     sill's color-only `Effects` deliberately doesn't cover.
//     (`BorderEffect` stays here as a config token too, but since sill
//     1.10 its DRAWING delegates to sill's shared `Effects` atom —
//     `borderEffectFor` + `resolveBorder` in the adapter — so the neon
//     border shares ONE vocabulary with facet instead of a perch-local
//     hue table. `EffectIntensity` is sill's shared knob since 0.6.x
//     adoption — typealiased below with a CGFloat `scale` shim.)
//
// Stays in Core (no AppKit / CoreGraphics colors): the parsed config
// carries `ThemeSpec` + the enums across the seam; the Adapter
// (HintPainter) resolves them into NSColors at draw time.

import CoreGraphics
import Foundation
import Palette

// MARK: - Theme name → ThemeSpec (sill bridge)

/// Pill-background opacity perch paints behind the hint glyphs. This is
/// perch's app-specific pill-surface treatment (the frosted translucent
/// pill), NOT part of the shared `sill` palette — sill's `ThemeSpec`s
/// leave `backgroundAlpha` nil because facet's panels are opaque. Light
/// themes ride higher (the pale fill would wash out under the frost
/// otherwise); dark themes keep the historical 0.30. Derived from sill's
/// `isLight` luminance test (background brightness) rather than a
/// theme-name list, so new catalog light themes (`github-light`, …)
/// are handled automatically — no perch-local
/// theme-name list to drift out of sync with sill (atelier north star).
public func perchPillAlpha(for spec: ThemeSpec) -> Double {
    spec.isLight ? 0.85 : 0.30
}

/// Fallback pill background for the `system` theme. sill's `system`
/// `ThemeSpec` carries `background == nil` (vibrancy fall-through for
/// facet's adaptive panel); perch's pill is a dark frosted chip
/// regardless of the macOS appearance, so it needs a concrete fill.
/// Black at the default translucency = the historical perch `system`
/// look.
public let perchSystemPillBgHex: UInt32 = 0x000000

/// perch's `system` theme spec. NOT sill's `system` preset (an adaptive
/// vibrancy panel with `background == nil` + dynamic label colors):
/// perch's surface is a dark translucent pill that does NOT flip with
/// the OS appearance, so it keeps white text on a black fill and only
/// borrows the OS control-accent via the `primary` sentinel (0). This is
/// the legitimate "background is per-app" surface difference between facet's panel
/// and perch's pill (atelier Q6: the dark pill stays a divergence; the
/// concrete black `background` auto-derives `backgroundMode == .fixed`).
/// `muted` is a placeholder — perch never reads it.
public let perchSystemSpec = ThemeSpec(
    background: HexColor(perchSystemPillBgHex),
    foreground: HexColor(0xFFFFFF),
    muted: HexColor(0xFFFFFF),
    primary: HexColor(systemPrimarySentinel),
    font: .system,
    error: HexColor(defaultErrorHex),
    backgroundAlpha: 0.30)   // dark pill → the historical default frost

/// Resolve a canonical theme name into the `ThemeSpec` perch renders:
/// sill's authoritative palette plus perch's one app-specific overlay,
/// the frosted-pill translucency (`backgroundAlpha`). `system` returns
/// perch's own dark-pill spec. The name must come from `ThemeSelection`:
/// any other name traps in sill's `paletteForCanonical`.
public func perchThemeSpec(_ name: String) -> ThemeSpec {
    if name == "system" { return perchSystemSpec }
    var spec = paletteForCanonical(name)
    spec.backgroundAlpha = perchPillAlpha(for: spec)  // perch frost overlay
    return spec
}

/// What a raw `[overlay].theme` / `overlay --theme` value selects. Built in
/// Core because PerchApp doesn't link Palette.
public enum ThemeSelection: Sendable, Equatable {
    /// A concrete catalog name. `random` is already rolled to one, so the
    /// theme stays the same until the value is read again.
    case builtin(String)
    /// The name of a `[overlay.themes.<name>]` palette.
    case custom(String)
    /// No theme has this name. `hint` says why, or which name is close.
    case unknown(hint: String?)

    public init(_ raw: String, customPalettes: [String: ThemeSpec]) {
        switch classifyThemeName(raw, extras: customPalettes.keys.sorted()) {
        case .canonical(let name) where customPalettes[name] != nil:
            self = .custom(name)
        case .canonical("random"):
            self = .builtin(concreteRandomThemeName())
        case .canonical(let name):
            self = .builtin(name)
        case .retired(let tombstone):
            self = .unknown(hint: tombstone.story)
        case .unknown(let suggestion):
            self = .unknown(hint: suggestion.map { "did you mean \"\($0)\"?" })
        }
    }
}

// MARK: - Config tokens

/// A config value spelled by its raw value, such as `pill-shape = "tag"`.
public protocol ConfigToken: RawRepresentable, CaseIterable, Equatable, Sendable
where RawValue == String {
    /// The spellings `parse` accepts besides the raw values.
    static var aliases: [(spelling: String, value: Self)] { get }
}

extension ConfigToken {
    public static var aliases: [(spelling: String, value: Self)] { [] }

    /// Every spelling `parse` accepts, lowercase — the key's enum domain in
    /// the schema.
    static var acceptedSpellings: [String] {
        allCases.map(\.rawValue) + aliases.map(\.spelling)
    }

    /// Parse a raw value or an alias, trimmed and case-insensitive; nil on
    /// anything else.
    public static func parse(_ s: String) -> Self? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        return Self(rawValue: t) ?? aliases.first { $0.spelling == t }?.value
    }
}

/// An effect kind whose `random` stands for one of the others.
public protocol RandomizableEffect: ConfigToken {
    static var off: Self { get }
    static var random: Self { get }
}

extension RandomizableEffect {
    /// Roll `random` to a concrete kind — never `off`, so `random` always
    /// shows something. Every other kind passes through.
    public func resolvingRandom() -> Self {
        guard self == .random else { return self }
        let pool = Self.allCases.filter { $0 != .random && $0 != .off }
        return pool.randomElement() ?? .off
    }
}

/// What the modifier-badge corner annotation shows when a modifier
/// is held during hint mode.
///   - `.off` — no badge at all
///   - `.glyph` — `⌃⌥⇧⌘` Apple-canonical glyphs (the historical
///     behaviour; off-but-with-modifier renders as `⌘`, `⇧`, etc.)
///   - `.action` — glyph + a short action verb (`⌘ Copy`, `⇧ Right`,
///     `⌥ Focus`, `⌘⇧ Chain`) so the user reads exactly what the
///     resolve will do
public enum ModifierBadgeStyle: String, ConfigToken {
    case off
    case glyph
    case action

    /// The quoted bool spellings, from when the key was a bool.
    public static let aliases: [(spelling: String, value: ModifierBadgeStyle)] = [
        ("true", .glyph), ("false", .off), ("yes", .glyph), ("no", .off),
        ("on", .glyph), ("1", .glyph), ("0", .off),
    ]
}

/// Pill geometry preset. The historical perch shape is `.pill`
/// (10pt rounded rect); the alternates let users dial visual
/// density up or down without changing the theme palette.
///
/// `.underline` is an outlier — no rounded body, just an
/// accent-colored bar under the label. Useful on light themes
/// where a filled pill reads as noise.
///
/// `.circle` is best for single-character labels (the natural
/// case at the top of perch's alphabet). The painter falls back
/// to `.pill` for 2+ char labels so geometry never crops the text.
public enum PillShape: String, ConfigToken {
    case pill                 // 10pt rounded rect — historical default
    case square               // sharp-corner rect (1pt corner)
    case circle               // 1-char only; falls back to .pill for 2+
    case underline            // bar under text, no body
    case tag = "tag"          // pill + small triangle pointing at element
}

/// What perch does to the resolving (winning) pill on hint match.
/// Mirrors wand's `[gesture.effect] match` vocabulary verbatim,
/// scoped to perch's single-pill resolve target. Only the WINNING
/// pill animates — the rest dismiss immediately so the existing
/// snappy UX is preserved.
///
/// `intensity` (see `EffectIntensity`) multiplies the effect's
/// magnitude (scale / shake distance / particle count) but does
/// **not** lengthen the duration — perch's UX guidance is "AXPress
/// fires within ~150ms of the resolve" and the effect rides on top
/// of that window.
public enum MatchEffect: String, RandomizableEffect {
    /// Default — pill vanishes the instant the hint resolves.
    case off
    /// Pill fades to alpha 0 over 120ms.
    case fade
    /// Pill scales 1.0 → ~1.4 and fades simultaneously over 140ms.
    case explode
    /// Pill translates downward off-screen while fading.
    case drop
    /// Pill translates upward off-screen while fading.
    case rise
    /// Pill slides out to the left while fading.
    case slideLeft = "slide-left"
    /// Pill slides out to the right while fading.
    case slideRight = "slide-right"
    /// Pill jitters in place (small high-frequency 2-D shake) and
    /// fades — same vocabulary as wand's `vibrate` (distinct from
    /// `unmatch.shake`, which is horizontal-only over the red flash).
    case vibrate
    /// Particle burst from the pill center radiating outward with
    /// gravity. Most attention-grabbing — natural on `match` since
    /// it's the moment the resolve actually fires.
    case fireworks
    /// Particles rain down past the pill with gravity. Same particle
    /// engine as `fireworks`, different emission pattern.
    case confetti
    /// Pick a random non-`none` non-`random` kind each resolve.
    case random
}

/// What perch does when the user types a key that doesn't match
/// any visible label, or hits a non-letter key. The existing 200ms
/// **red flash** is the baseline — `unmatch` layers an additional
/// motion on top so the user FEELS the miss (motion is faster to
/// process than color).
public enum UnmatchEffect: String, RandomizableEffect {
    case off
    /// Pills shake horizontally ±4pt over 200ms (3 oscillations).
    case shake
    /// Pills fade out during the 200ms window.
    case fade
    /// Pills drop downward off-screen while fading.
    case drop
    /// Pills float upward while fading.
    case rise
    /// Pills slide out to the left while fading.
    case slideLeft = "slide-left"
    /// Pills slide out to the right while fading.
    case slideRight = "slide-right"
    /// Pills jitter in place (2-D shake distinct from horizontal
    /// `shake`) — wand's `vibrate` vocabulary.
    case vibrate
    /// Particle burst from each pill's center.
    case fireworks
    /// Particles rain past each pill with gravity.
    case confetti
    /// Pick a random non-`none` non-`random` kind each miss.
    case random
}

/// Entrance animation for the hint pills — symmetric with
/// `MatchEffect` / `UnmatchEffect` / `narrowEffect`, but fires
/// when the overlay APPEARS rather than disappears. The kind
/// vocabulary intentionally mirrors the exit-side kinds so users
/// can pair them ("rises in on entry, drops out on resolve").
///
/// `intensity` (see `EffectIntensity`) multiplies spatial dimension.
/// `effectDurationScale` lengthens the entrance window; cascade
/// uses the duration as the PER-PILL window — total time is
/// `duration + perPillDelay * pillCount`.
public enum AppearEffect: String, RandomizableEffect {
    /// No appear animation — pills paint at full size, no delay.
    case off
    /// 150ms scale-in 0.85 → 1.0 ease-out cubic — the historical
    /// perch default. Stays as the new default because it's the
    /// subtle option that doesn't shock the user on every activate.
    case pop
    /// Pills appear one after another with a small stagger,
    /// painting from top-left to bottom-right.
    case cascade
    /// Alpha 0 → 1 over the duration, no scale.
    case fadeIn = "fade-in"
    /// Pills appear from above, falling into their target rect.
    case dropIn = "drop-in"
    /// 0.4 → 1.0 scale + 0 → 1 alpha — like `explode` in reverse.
    case bloom
    /// Pick a random non-`none` non-`random` kind each activation.
    case random
}

/// Neon border preset for the pill perimeter. The case names map
/// 1:1 onto sill `Effects`' shared `EffectSpec` catalog — the macOS
/// adapter resolves each via `borderEffectFor(rawValue)` and draws
/// it with sill's pure `resolveBorder`, so perch and facet share ONE
/// border vocabulary (perch's own hue table lived here until sill
/// 1.10). Layered on top of the theme palette; the theme picks pill
/// body colors, this picks the border's identity. Off by default —
/// every pill keeps the existing 1pt accent-tinted hairline.
public enum BorderEffect: String, RandomizableEffect {
    case off
    case neon                   // electric cyan on blue base
    case cyber                  // teal / aqua matrix
    case vapor                  // synthwave pink → purple
    case kawaii                 // soft pastels
    case rainbow                // full-spectrum hue rotation
    case random                 // pick a non-off non-random kind at activation
}

/// Overall magnitude scaler for `match` / `unmatch` effects — sill
/// Palette's shared knob (subtle 0.6× / normal 1.0× / bold 1.6× /
/// wild 2.5×, identical `parse`). The typealias keeps every PerchCore
/// signature compiling without an `import Palette` in each adapter
/// file; the `scale` shim preserves perch's CGFloat spelling of sill's
/// `multiplier` (Double). Multiplies the effect's spatial dimension
/// (explode scale, shake amplitude) but not its duration — the latency
/// budget is fixed.
public typealias EffectIntensity = Palette.EffectIntensity

public extension EffectIntensity {
    /// perch's CGFloat view of sill's `multiplier`.
    var scale: CGFloat { CGFloat(multiplier) }
}
