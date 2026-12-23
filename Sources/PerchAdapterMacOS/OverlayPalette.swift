// The colours and the font that every overlay draws with.

import AppKit
import Palette
import PaletteKit
import PerchCore

extension ResolvedPalette {
    /// The palette that `[overlay]` asks for: a custom one, or the theme of
    /// that name, with `accent` as its primary colour. `background` is never
    /// nil, and `backgroundAlpha` is the opacity of a pill over the blur.
    @MainActor
    static func overlay(_ config: OverlayConfig) -> ResolvedPalette {
        let spec = config.customThemeName.flatMap { config.customPalettes[$0] }
            ?? perchThemeSpec(config.theme)
        let resolved = resolve(spec)
        // `accent = "system"` leaves the theme its own.
        let accent = config.accent == "system" ? nil : parseColorToken(config.accent)
        return resolved.with(
            background: .some(resolved.background ?? NSColor(hex: perchSystemPillBgHex)),
            primary: accent.map { NSColor(hex: $0.rgb, CGFloat($0.alpha)) },
            backgroundAlpha: .some(resolved.backgroundAlpha ?? 0.30))
    }

    /// The font of a label, as sill's pills set it. The menu font has no
    /// weights, so it becomes the system font.
    @MainActor
    func labelFont(size: Double) -> NSFont {
        font == .menu
            ? .systemFont(ofSize: size, weight: .semibold)
            : uiFont(CGFloat(size), .semibold)
    }
}
