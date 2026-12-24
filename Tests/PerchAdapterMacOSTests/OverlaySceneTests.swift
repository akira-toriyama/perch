import AppKit
import Effects
import PerchCore
import Testing
import ThemeKitUI

@testable import PerchAdapterMacOS

/// What the overlay shows at a given time.
@MainActor
struct OverlaySceneTests {
    private typealias Pill = ThemedPillCanvasView.Pill

    private func hint(_ keys: String, x: CGFloat = 100, y: CGFloat = 100) -> Hint {
        Hint(keys: keys, element: UIElement(
            id: keys, role: "Button", label: "",
            frame: CGRect(x: x, y: y, width: 40, height: 20)))
    }

    /// Three labels, of which two start with `a`.
    private var hints: [Hint] { [hint("aa"), hint("ab", x: 200), hint("s", x: 300)] }

    private func scene(
        _ toml: String = "", _ hints: [Hint]? = nil,
        placement: PillPlacement = .elementTopLeft, now: Double = 0
    ) -> OverlayScene {
        let config = decoded(toml).rolledForActivation()
        return OverlayScene(
            hints ?? self.hints, look: OverlayLook(config),
            effects: OverlayEffects(config, bundleID: nil), placement: placement, now: now)
    }

    private func isAtRest(_ pill: Pill) -> Bool {
        pill.transform.isIdentity && pill.opacity == 1
    }

    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }

    // MARK: - appear

    /// Half of the 0.15 s, where ease-out cubic is at 0.875.
    @Test(arguments: [
        ("off", 1, 0, 1), ("pop", 0.98125, 0, 1), ("fade-in", 1, 0, 0.875),
        ("drop-in", 1, -5, 0.875), ("bloom", 0.925, 0, 0.875), ("cascade", 0.95, 0, 0.875),
    ] as [(String, Double, Double, Double)])
    func appearMovesThePillsIntoPlace(_ kind: String, scale: Double, dy: Double, alpha: Double) {
        let scene = scene("[overlay.effect]\nappear = \"\(kind)\"")
        let first = scene.pills(at: 0.075)[0]
        #expect(close(first.transform.a, scale) && close(first.transform.d, scale))
        #expect(close(first.transform.ty, dy) && first.transform.tx == 0)
        #expect(close(first.opacity, alpha))
        #expect(scene.pills(at: scene.restsAt).allSatisfy(isAtRest))
    }

    @Test func aCascadeStartsEachPillAfterTheOneBefore() {
        let scene = scene("[overlay.effect]\nappear = \"cascade\"\nduration-scale = 2.0")
        // The third pill waits for 2 × 0.03 × 2 s.
        #expect(scene.pills(at: 0.119).map { $0.opacity > 0 } == [true, true, false])
        #expect(scene.pills(at: 0.125)[2].opacity > 0)
        #expect(close(scene.restsAt, 0.42))
        #expect(!isAtRest(scene.pills(at: 0.41)[2]))
    }

    /// The pills that leave count, too: they are drawn as well.
    @Test func moreThan100PillsMoveAtHalfTheRate() {
        let many = (0..<101).map { hint("a\($0)") }
        let narrow = "[overlay.effect]\nnarrow = \"fade\""
        #expect(scene("", Array(many.dropLast())).frameInterval == 1.0 / 60)
        var scene = scene(narrow, many)
        #expect(scene.frameInterval == 1.0 / 30)
        scene.narrow(to: [many[0]], typed: "a0", now: 1)
        #expect(scene.frameInterval == 1.0 / 30)
        scene.narrow(to: [many[0]], typed: "a0", now: 2)
        #expect(scene.frameInterval == 1.0 / 60)
    }

    /// The first key ruled most pills out, and they are gone when the second one
    /// plays the match or the miss.
    @Test func thePillsThatAreGoneDoNotSlowTheEnding() {
        let many = (0..<101).map { hint("a\($0)") }
        var narrowed = scene("[overlay.effect]\nnarrow = \"fade\"", many)
        narrowed.narrow(to: [many[0]], typed: "a0", now: 1)
        var matched = narrowed, missed = narrowed
        matched.match(many[0], now: 2)
        missed.miss(now: 2)
        #expect(matched.frameInterval == 1.0 / 60 && missed.frameInterval == 1.0 / 60)
    }

    @Test func theIntensityScalesTheDistanceAndNotTheTime() {
        let scene = scene("[overlay.effect]\nappear = \"drop-in\"\nintensity = \"wild\"")
        #expect(close(scene.pills(at: 0)[0].transform.ty, -100))
        #expect(close(scene.restsAt, 0.15))
    }

    @Test func withoutAnimationsEveryPillIsThereAtOnce() {
        let scene = scene("""
            [overlay]
            anim-enabled = false
            [overlay.effect]
            appear = "bloom"
            match = "fade"
            """)
        #expect(scene.restsAt == 0 && scene.pills(at: 0).allSatisfy(isAtRest))
        #expect(scene.effects == .none)
    }

    // MARK: - narrow

    @Test func aTypedLetterLightsThePillsThatAreLeft() {
        var scene = scene("[overlay.effect]\nnarrow = \"drop\"\n[overlay.border]\neffect = \"neon\"")
        scene.narrow(to: Array(hints.prefix(2)), typed: "a", now: 1)
        let left = scene.pills(at: 1)
        #expect(left.map(\.label) == ["AA", "AB"] && left.allSatisfy { $0.borderEffect == nil })
        #expect(left.allSatisfy { $0.state == .matched && $0.typedCount == 1 && isAtRest($0) })

        // The other one falls 120 pt and fades, in 0.18 s, as it looked at rest.
        let leaving = scene.leavingPills(at: 1.09)
        #expect(leaving.map(\.label) == ["S"] && leaving[0].state == .idle)
        #expect(close(leaving[0].transform.ty, 105) && close(leaving[0].opacity, 0.125))
        #expect(close(scene.restsAt, 1.18) && scene.leavingPills(at: 1.18).isEmpty)
    }

    /// Backspace: the pill is back in its place, and not on its way off too.
    @Test func backspaceBringsThePillsBack() {
        var scene = scene("[overlay.effect]\nnarrow = \"fade\"")
        let before = scene.pills(at: 1)
        scene.narrow(to: Array(hints.prefix(2)), typed: "a", now: 1)
        scene.narrow(to: hints, typed: "", now: 1.05)
        #expect(scene.pills(at: 1.05) == before)
        #expect(scene.leavingPills(at: 1.05).isEmpty)
    }

    @Test func theSecondKeyDoesNotStopThePillsOfTheFirst() {
        var scene = scene("[overlay.effect]\nnarrow = \"fade\"")
        scene.narrow(to: Array(hints.prefix(2)), typed: "a", now: 1)
        scene.narrow(to: [hints[1]], typed: "ab", now: 1.1)
        #expect(scene.leavingPills(at: 1.15).map(\.label) == ["S", "AA"])
        #expect(scene.leavingPills(at: 1.2).map(\.label) == ["AA"])
    }

    /// Hundreds of pills can leave at once.
    @Test(arguments: ["fireworks", "confetti"])
    func aPillThatLeavesThrowsNoParticles(_ kind: String) {
        var scene = scene("[overlay.effect]\nnarrow = \"\(kind)\"")
        scene.narrow(to: [hints[2]], typed: "s", now: 1)
        #expect(scene.particles(at: 1.05).isEmpty)
        #expect(scene.leavingPills(at: 1.05).allSatisfy { $0.opacity < 1 })
    }

    @Test func offRemovesThePillsAtOnce() {
        var scene = scene("[overlay.effect]\nnarrow = \"off\"")
        scene.narrow(to: [hints[2]], typed: "s", now: 1)
        #expect(scene.leavingPills(at: 1).isEmpty)
    }

    // MARK: - match

    @Test(arguments: [
        ("fade", 0.12, 1, 0, 0, 0.125), ("explode", 0.14, 1.35, 0, 0, 0.125),
        ("drop", 0.18, 1, 0, 105, 0.125), ("rise", 0.18, 1, 0, -105, 0.125),
        ("slide-left", 0.18, 1, -140, 0, 0.125), ("slide-right", 0.18, 1, 140, 0, 0.125),
        ("fireworks", 0.22, 1, 0, 0, 1), ("confetti", 0.22, 1, 0, 0, 1),
    ] as [(String, Double, Double, Double, Double, Double)])
    func matchMovesThePickedPillOnly(
        _ kind: String, duration: Double, scale: Double, dx: Double, dy: Double, alpha: Double
    ) throws {
        var scene = scene("[overlay.effect]\nmatch = \"\(kind)\"")
        scene.match(hints[1], now: 1)
        #expect(close(try #require(scene.endsAt), 1 + duration))
        let pills = scene.pills(at: 1 + duration / 2)
        #expect(isAtRest(pills[0]) && isAtRest(pills[2]))
        #expect(close(pills[1].transform.a, scale) && close(pills[1].opacity, alpha))
        #expect(close(pills[1].transform.tx, dx) && close(pills[1].transform.ty, dy))
    }

    @Test func vibrateEndsInPlaceAndFaint() throws {
        var scene = scene("[overlay.effect]\nmatch = \"vibrate\"")
        scene.match(hints[0], now: 1)
        // 3 pt down at the start: the vertical wave starts at its crest.
        #expect(close(scene.pills(at: 1)[0].transform.ty, 3))
        let last = scene.pills(at: try #require(scene.endsAt))[0]
        #expect(close(last.transform.tx, 0) && close(last.transform.ty, 0))
        #expect(close(last.opacity, 0.4))
    }

    // MARK: - miss

    @Test func aMissTurnsEveryPillRedFor200Milliseconds() throws {
        var scene = scene("[overlay.effect]\nunmatch = \"off\"\n[overlay.border]\neffect = \"neon\"")
        scene.narrow(to: Array(hints.prefix(2)), typed: "a", now: 1)
        scene.miss(now: 2)
        #expect(close(try #require(scene.endsAt), 2.2))
        #expect(scene.pills(at: 2.1).allSatisfy {
            $0.state == .miss && $0.typedCount == 0 && $0.borderEffect == nil && isAtRest($0)
        })
    }

    @Test(arguments: [
        ("shake", 0.05, 3, 1), ("fade", 0.1, 0, 0.5), ("slide-left", 0.1, -140, 0.125),
        ("vibrate", 0.2, 0, 1),
    ] as [(String, Double, Double, Double)])
    func aMissMovesEveryPill(_ kind: String, after: Double, dx: Double, alpha: Double) {
        var scene = scene("[overlay.effect]\nunmatch = \"\(kind)\"")
        scene.miss(now: 1)
        for pill in scene.pills(at: 1 + after) {
            // A quarter of the time is three quarters of a cycle of `shake`.
            #expect(close(pill.transform.tx, kind == "shake" ? -dx : dx))
            #expect(close(pill.opacity, alpha))
        }
    }

    // MARK: - particles

    @Test(arguments: [("subtle", 8, 10), ("normal", 14, 18), ("bold", 22, 28), ("wild", 30, 30)])
    func aBurstHasAtMost30ParticlesPerPill(_ intensity: String, fireworks: Int, confetti: Int) {
        var scene = scene("""
            [overlay.effect]
            unmatch = "fireworks"
            match = "confetti"
            intensity = "\(intensity)"
            """)
        var picked = scene
        scene.miss(now: 1)
        #expect(scene.particles(at: 1).count == fireworks * hints.count)
        picked.match(hints[0], now: 1)
        #expect(picked.particles(at: 1).count == confetti)
        // From the middle of the picked pill.
        let frame = picked.look.frame(of: picked.pills(at: 1)[0])
        #expect(picked.particles(at: 1).allSatisfy { $0.x == frame.midX && $0.y == frame.midY })
        #expect(picked.particles(at: 1.221).isEmpty)
    }

    // MARK: - place and size

    @Test func aPillStartsAtTheCornerOfItsElement() {
        for shape in PillShape.allCases {
            let scene = scene("[overlay]\npill-shape = \"\(shape.rawValue)\"")
            var body = scene.look.frame(of: scene.pills(at: 1)[2])
            // The point of a tag reaches out of the element.
            if shape == .tag { body.origin.x += 6; body.size.width -= 6 }
            #expect(body.origin == CGPoint(x: 300, y: 100), "\(shape)")
            let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
            let text = ("S" as NSString).size(withAttributes: [.font: font])
            #expect(body.size == CGSize(
                width: ceil(text.width) + 24,
                height: ceil(font.boundingRectForFont.height) + 18), "\(shape)")
        }
    }

    @Test func aPillOfTheGridIsInTheMiddleOfItsCell() {
        for shape in PillShape.allCases {
            let scene = scene(
                "[overlay]\npill-shape = \"\(shape.rawValue)\"", placement: .elementCenter)
            var body = scene.look.frame(of: scene.pills(at: 1)[0])
            if shape == .tag { body.origin.x += 6; body.size.width -= 6 }
            #expect(body.midX == 120 && body.midY == 110, "\(shape)")
        }
    }

    // MARK: - displays

    /// A display above and to the left of the primary has negative
    /// coordinates.
    @Test func eachDisplayHasThePillsThatReachIntoIt() {
        let left = CGRect(x: -1000, y: -200, width: 1000, height: 800)
        let primary = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let far = CGRect(x: 1024, y: 0, width: 800, height: 600)
        let scene = scene("", [hint("a", x: -900, y: -100), hint("s", x: -10, y: 50), hint("d", x: 900)])

        let onLeft = scene.part(on: left).pills(at: 1)
        #expect(onLeft.map(\.label) == ["A", "S"])
        #expect(onLeft.map(\.position) == [CGPoint(x: 100, y: 100), CGPoint(x: 990, y: 250)])
        let onPrimary = scene.part(on: primary).pills(at: 1)
        #expect(onPrimary.map(\.label) == ["S", "D"])
        #expect(onPrimary.map(\.position) == [CGPoint(x: -10, y: 50), CGPoint(x: 900, y: 100)])
        #expect(scene.part(on: far).count == 0)
    }

    /// One main thread draws all displays.
    @Test func thePillsOfAllDisplaysSetTheRate() {
        let left = CGRect(x: -1000, y: 0, width: 1000, height: 768)
        let hints = (0..<101).map { hint("a\($0)", x: $0 < 50 ? -900 : 100) }
        #expect(scene("", hints).part(on: left).frameInterval == 1.0 / 30)
        #expect(scene("", Array(hints.dropLast())).part(on: left).frameInterval == 1.0 / 60)
    }

    @Test func theEffectsOfOneDisplayStayOnIt() {
        let left = CGRect(x: -1000, y: 0, width: 1000, height: 768)
        let primary = CGRect(x: 0, y: 0, width: 1024, height: 768)
        var scene = scene(
            "[overlay.effect]\nunmatch = \"fireworks\"\nnarrow = \"fade\"",
            [hint("a", x: -900), hint("s", x: 100), hint("d", x: 200)])
        scene.narrow(to: [hint("a", x: -900), hint("s", x: 100)], typed: "", now: 1)
        #expect(scene.part(on: left).leavingPills(at: 1).isEmpty)
        #expect(scene.part(on: primary).leavingPills(at: 1).map(\.position.x) == [200])
        scene.miss(now: 1)
        #expect(scene.part(on: left).particles(at: 1).allSatisfy { $0.x > 100 && $0.x < 200 })
        #expect(scene.part(on: primary).particles(at: 1).count == 14)
    }

    /// The cascade goes on over all displays, in the order of the hints.
    @Test func theCascadeGoesOnAcrossDisplays() {
        let scene = scene(
            "[overlay.effect]\nappear = \"cascade\"",
            [hint("a", x: 100), hint("s", x: -500), hint("d", x: 200)])
        let primary = scene.part(on: CGRect(x: 0, y: 0, width: 1024, height: 768))
        #expect(primary.pills(at: 0.05).map { $0.opacity > 0 } == [true, false])
    }

    // MARK: - a config that changes meanwhile

    @Test func aReloadDrawsWhatIsUpAndDoesNotBringItUpAgain() {
        var scene = scene()
        scene.narrow(to: Array(hints.prefix(2)), typed: "a", now: 1)
        let config = decoded("""
            [overlay]
            font-size = 30
            [overlay.effect]
            appear = "cascade"
            duration-scale = 5.0
            """)
        scene.restyle(OverlayLook(config), OverlayEffects(config, bundleID: nil), now: 2)
        let pills = scene.pills(at: 2)
        #expect(pills.allSatisfy(isAtRest) && pills.map(\.typedCount) == [1, 1])
        #expect(scene.look.style.fontSize == 30)
    }

    @Test func aReloadDuringTheLastEffectChangesNothing() {
        var scene = scene()
        scene.miss(now: 1)
        let config = decoded("[overlay]\nfont-size = 30")
        scene.restyle(OverlayLook(config), OverlayEffects(config, bundleID: nil), now: 1.1)
        #expect(scene.look.style.fontSize == 15 && scene.pills(at: 1.1)[0].state == .miss)
    }

    // MARK: - the names that perch and sill share

    @Test func theEffectNamesAreSills() {
        for effect in AppearEffect.allCases {
            #expect(EntranceEffect(effect).rawValue == effect.rawValue)
        }
        for effect in MatchEffect.allCases {
            #expect(ExitEffect(effect).rawValue == effect.rawValue)
        }
        for effect in UnmatchEffect.allCases where effect != .random {
            #expect(OverlayEffects.Miss(effect) == (effect == .shake
                ? .shake : .exit(ExitEffect(rawValue: effect.rawValue)!)))
        }
        for _ in 0..<32 {
            #expect(![.exit(.random), .exit(.off)].contains(OverlayEffects.Miss(.random)))
        }
    }
}
