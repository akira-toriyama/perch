import AppKit
import Palette
import PaletteKit
import PerchCore
import XCTest

@testable import PerchAdapterMacOS

/// The palette that the overlays draw with: the roles are sill's, and
/// `[overlay].accent` goes over the primary one.
@MainActor
final class PaletteResolveMappingTests: XCTestCase {

    /// sRGB components, so that two colours of different colour spaces compare
    /// by value.
    private func rgba(_ c: NSColor) -> [CGFloat] {
        let s = c.usingColorSpace(.sRGB) ?? c
        return [s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent]
    }

    private func assertSameColor(
        _ a: NSColor, _ b: NSColor, _ msg: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let x = rgba(a), y = rgba(b)
        for i in 0 ..< 4 {
            XCTAssertEqual(x[i], y[i], accuracy: 0.001, msg, file: file, line: line)
        }
    }

    func testNamedThemeRolesMatchSillResolve() {
        let cfg = decoded("[overlay]\ntheme = \"dracula\"")
        let palette = ResolvedPalette.overlay(cfg.overlay)
        let sill = resolve(perchThemeSpec("dracula"))
        assertSameColor(palette.primary, sill.primary, "primary")
        assertSameColor(palette.foreground, sill.foreground, "foreground")
        assertSameColor(palette.error, sill.error, "error")
        XCTAssertEqual(palette.font, sill.font, "font")
    }

    /// perch's `system` theme follows the accent of macOS, and its pill is dark
    /// with white text in either appearance.
    func testSystemThemeResolvesAccentToControlAccent() {
        let cfg = decoded("[overlay]\ntheme = \"system\"")
        let palette = ResolvedPalette.overlay(cfg.overlay)
        assertSameColor(palette.primary, .controlAccentColor,
                        "system theme accent ↦ controlAccentColor (sentinel)")
        assertSameColor(palette.foreground, NSColor(hex: 0xFFFFFF),
                        "system pill keeps white text")
    }

    func testAccentOverrideWinsOverThemeAccent() {
        let cfg = decoded(
            "[overlay]\ntheme = \"dracula\"\naccent = \"#ff00ff\"")
        let palette = ResolvedPalette.overlay(cfg.overlay)
        assertSameColor(palette.primary, NSColor(hex: 0xFF00FF),
                        "explicit accent overrides the theme accent")
        assertSameColor(palette.foreground, resolve(perchThemeSpec("dracula")).foreground,
                        "override leaves the text on the theme")
    }

    /// `accent = "system"` (the default) means "no override".
    func testAccentSystemKeepsThemeAccent() {
        let cfg = decoded(
            "[overlay]\ntheme = \"dracula\"\naccent = \"system\"")
        let palette = ResolvedPalette.overlay(cfg.overlay)
        assertSameColor(palette.primary, resolve(perchThemeSpec("dracula")).primary,
                        "accent=system falls through to the theme accent")
    }

    /// Every overlay fills its pills, so no theme may leave the background or
    /// its opacity open.
    func testEveryThemeHasATranslucentPill() {
        for name in canonicalThemeNames {
            let palette = ResolvedPalette.overlay(
                decoded("[overlay]\ntheme = \"\(name)\"").overlay)
            XCTAssertNotNil(palette.background, name)
            // `random` is another theme at each call.
            guard name != "random" else { continue }
            XCTAssertEqual(
                Double(palette.backgroundAlpha ?? 0), perchThemeSpec(name).backgroundAlpha ?? 0.30,
                accuracy: 0.001, name)
        }
    }

    /// Semibold in every font, and never the menu font, which has no weights.
    func testLabelsAreSemiboldInEveryFont() {
        for name in canonicalThemeNames {
            let font = ResolvedPalette.overlay(
                decoded("[overlay]\ntheme = \"\(name)\"").overlay).labelFont(size: 20)
            XCTAssertEqual(font.pointSize, 20, name)
            let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
            let weight = traits?[.weight] as? Double ?? 0
            XCTAssertEqual(weight, NSFont.Weight.semibold.rawValue, accuracy: 0.05, name)
        }
    }
}
