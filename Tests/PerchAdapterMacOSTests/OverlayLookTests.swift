import AppKit
import PerchCore
import TestSupport
import Testing
import ThemeKitUI

@testable import PerchAdapterMacOS

/// The parts of the pill's look in `docs/capabilities.md` §3 where sill draws
/// something else unless perch asks for its own.
@MainActor
struct OverlayLookTests {
    /// One pill, drawn on nothing.
    @MainActor private struct Picture {
        static let size = CGSize(width: 120, height: 100)
        let raster: Raster
        /// The outline of the pill, in points.
        let frame: CGRect
        private var scale: CGFloat { CGFloat(raster.w) / Self.size.width }

        init(_ toml: String, _ change: (inout OverlayScene, Hint) -> Void = { _, _ in }) {
            let config = decoded("""
                [overlay]
                blur-enabled = false
                \(toml)
                [overlay.effect]
                appear = "off"
                narrow = "off"
                unmatch = "off"
                """)
            let hint = Hint(keys: "as", element: UIElement(
                id: "1", role: "Button", label: "", frame: CGRect(x: 30, y: 30, width: 40, height: 20)))
            var scene = OverlayScene(
                [hint], look: OverlayLook(config), effects: OverlayEffects(config, bundleID: nil),
                placement: .elementTopLeft, now: 0)
            change(&scene, hint)
            frame = scene.look.frame(of: scene.pills(at: 1)[0])
            raster = rasterizeHosted(
                OverlayView(scene: scene), width: Self.size.width, height: Self.size.height)
        }

        /// The opacity of what is drawn `distance` pt above the outline, or below
        /// it where that is negative, in the middle of the pill.
        func alpha(above distance: CGFloat) -> Double {
            raster.at(Int(frame.midX * scale), Int(((frame.minY - distance) * scale).rounded(.down))).a
        }

        /// The left and the right end of what differs from `other`, in points.
        func ends(ofWhatDiffersFrom other: Picture) -> (left: CGFloat, right: CGFloat)? {
            let columns = (0..<raster.w).filter { x in
                (0..<raster.h).contains { abs(raster.at(x, $0).a - other.raster.at(x, $0).a) > 0.1 }
            }
            guard let first = columns.first, let last = columns.last else { return nil }
            return (CGFloat(first) / scale, CGFloat(last + 1) / scale)
        }
    }

    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.02 }

    @Test func theBorderOfAMissIsAt95Percent() {
        let picture = Picture("") { scene, _ in scene.miss(now: 0) }
        #expect(close(picture.alpha(above: 0.5), 0.95), "\(picture.alpha(above: 0.5))")
        #expect(picture.alpha(above: 1.5) == 0)
    }

    /// 7 pt of `NSShadow`, which is a radius of 3.5 in SwiftUI.
    @Test func theGlowOfAMatchEndsWithinTenPoints() {
        let picture = Picture("") { scene, hint in scene.narrow(to: [hint], typed: "a", now: 0) }
        #expect(picture.alpha(above: 3) > 0.05, "\(picture.alpha(above: 3))")
        #expect(picture.alpha(above: 10) < 0.01, "\(picture.alpha(above: 10))")
    }

    /// The bar is the last 2 pt of the pill.
    @Test func theBarOfAnIdleUnderlineIsAt55Percent() {
        let idle = Picture("pill-shape = \"underline\"")
        #expect(close(idle.alpha(above: 1 - idle.frame.height), 0.55))
        let typed = Picture("pill-shape = \"underline\"") { scene, hint in
            scene.narrow(to: [hint], typed: "a", now: 0)
        }
        #expect(typed.alpha(above: 1 - typed.frame.height) == 1)
    }

    /// Half of the 4 pt are outside.
    @Test func theNeonBorderIsCentredOnTheOutline() {
        let picture = Picture("[overlay.border]\neffect = \"neon\"\nglow = false\nwidth = 4.0")
        #expect(close(picture.alpha(above: 1.5), 0.95), "\(picture.alpha(above: 1.5))")
        #expect(picture.alpha(above: 2.5) == 0)
    }

    @Test func theGlowOfTheNeonBorderEndsWithinNinePoints() {
        let picture = Picture("[overlay.border]\neffect = \"neon\"\nwidth = 1.5")
        #expect(picture.alpha(above: 3) > 0.05, "\(picture.alpha(above: 3))")
        #expect(picture.alpha(above: 9) < 0.01, "\(picture.alpha(above: 9))")
    }

    /// In the font of this theme it would start left of the pill.
    @Test func theBadgeStaysInsideThePill() throws {
        let theme = "theme = \"dracula\""
        let badge = Picture(theme) { scene, _ in scene.badge = "⌘ Copy" }
        let ends = try #require(badge.ends(ofWhatDiffersFrom: Picture(theme)))
        #expect(ends.left > badge.frame.minX && ends.right < badge.frame.maxX, "\(ends) in \(badge.frame)")
    }
}
