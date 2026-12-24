import AppKit
import Effects
import PerchCore
import Testing

@testable import PerchAdapterMacOS

/// One activation after another on the same `OverlayWindow`. The hint is off
/// every screen.
@MainActor
@Suite(.serialized)
struct OverlayWindowTests {
    private let hint = Hint(keys: "a", element: UIElement(
        id: "1", role: "Button", label: "",
        frame: CGRect(x: -90_000, y: -90_000, width: 10, height: 10)))

    private func show(_ overlay: OverlayWindow, for bundleID: String? = nil) {
        overlay.show(
            [hint], placement: .elementTopLeft, bundleID: bundleID, badgeVerb: { _ in "" })
    }

    private static let random = decoded("""
        [overlay.effect]
        appear = "random"

        [overlay.border]
        effect = "random"

        [behavior."com.example.app"]
        appear-effect = "random"
        """)

    /// `random` is rolled when an activation starts, and stays for all of its
    /// frames.
    @Test(arguments: [nil, "com.example.app"])
    func eachActivationRollsAgain(_ bundleID: String?) throws {
        let overlay = OverlayWindow(config: Self.random)
        var appear: Set<EntranceEffect> = []
        var border: Set<UInt32> = []
        for _ in 0..<64 {
            show(overlay, for: bundleID)
            let scene = try #require(overlay.scene)
            overlay.present([hint], typed: "a")
            overlay.setModifierFlags(.maskShift)
            #expect(overlay.scene?.effects == scene.effects)
            #expect(overlay.scene?.look.border?.steady == scene.look.border?.steady)
            appear.insert(scene.effects.appear)
            border.insert(try #require(scene.look.border?.steady))
        }
        overlay.hide()
        #expect(appear.count > 1 && appear.isDisjoint(with: [.off, .random]))
        #expect(border.count > 1)
    }

    /// A reload while the overlay is up draws the next frame from the new
    /// config, so that one is rolled as well.
    @Test func aReloadNeverLeavesRandomToTheFrames() throws {
        let overlay = OverlayWindow(config: .default)
        show(overlay)
        overlay.updateConfig(Self.random)
        let scene = try #require(overlay.scene)
        #expect(![.off, .random].contains(scene.effects.appear) && scene.look.border != nil)
        overlay.hide()
    }

    @Test func theEndOfAnEffectDoesNotTakeDownTheNextActivation() async throws {
        let overlay = OverlayWindow(config: .default)
        var ended = 0
        show(overlay)
        overlay.playMiss { ended += 1 }
        show(overlay)
        try await Task.sleep(for: .milliseconds(400))
        #expect(ended == 0 && overlay.scene?.pills(at: 0).first?.state == .idle)

        overlay.playMiss { ended += 1 }
        try await Task.sleep(for: .milliseconds(400))
        #expect(ended == 1 && overlay.scene == nil)
    }

    /// The pill that has the same label in the next activation is at rest.
    @Test func theRestOfAMatchDoesNotReachTheNextActivation() throws {
        let overlay = OverlayWindow(config: decoded("""
            [overlay.effect]
            appear = "off"
            match = "drop"
            """))
        show(overlay)
        overlay.playMatch(hint)
        show(overlay)
        let now = Date.timeIntervalSinceReferenceDate + 0.09
        let pill = try #require(overlay.scene?.pills(at: now).first)
        #expect(pill.transform.isIdentity && pill.opacity == 1)
        overlay.hide()
    }

    @Test func withoutAnimationsAMissEndsAtOnce() {
        let overlay = OverlayWindow(config: decoded("[overlay]\nanim-enabled = false"))
        var ended = false
        show(overlay)
        overlay.playMiss { ended = true }
        #expect(ended && overlay.scene == nil)
    }

    /// The clock stops on the frame where everything is in place.
    @Test func theClockEndsWithTheEffect() {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let frames = Array(EffectClock(end: 100.04, interval: 1.0 / 60).entries(from: start, mode: .normal))
        #expect(frames.map(\.timeIntervalSinceReferenceDate).map { ($0 * 1000).rounded() / 1000 }
            == [100, 100.017, 100.033, 100.04])
        #expect(Array(EffectClock(end: 99, interval: 1.0 / 60).entries(from: start, mode: .normal)) == [start])
    }
}
