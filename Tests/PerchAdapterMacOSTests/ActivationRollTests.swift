import AppKit
import PerchCore
import Testing

@testable import PerchAdapterMacOS

/// The canvas rolls a `random` entrance and border when an activation starts,
/// and draws every frame of that activation with the same kinds.
@MainActor
struct ActivationRollTests {

    private func canvas() -> OverlayCanvas {
        OverlayCanvas(
            frame: NSRect(x: 0, y: 0, width: 100, height: 100),
            config: PerchConfig.parse("""
                [overlay.effect]
                appear = "random"

                [overlay.border]
                effect = "random"

                [behavior."com.example.app"]
                appear-effect = "random"
                """))
    }

    @Test(arguments: [nil, "com.example.app"])
    func eachActivationRollsAgain(_ bundleID: String?) {
        let canvas = canvas()
        var appear: Set<AppearEffect> = []
        var border: Set<BorderEffect> = []
        for _ in 0..<64 {
            canvas.beginActivation(bundleID: bundleID)
            let kinds = (canvas.effectiveAppear(), canvas.config.border.effect)
            for _ in 0..<8 {
                #expect(canvas.effectiveAppear() == kinds.0)
                #expect(canvas.config.border.effect == kinds.1)
            }
            appear.insert(kinds.0)
            border.insert(kinds.1)
        }
        #expect(appear.count > 1 && appear.isDisjoint(with: [.off, .random]))
        #expect(border.count > 1 && border.isDisjoint(with: [.off, .random]))
    }

    /// A reload while the overlay is up draws its next frame from the new
    /// config, so that config is rolled as well.
    @Test func aReloadNeverLeavesRandomToTheFrames() {
        let canvas = canvas()
        canvas.beginActivation(bundleID: nil)
        canvas.updateConfig(PerchConfig.parse("""
            [overlay.effect]
            appear = "random"

            [overlay.border]
            effect = "random"
            """))
        #expect(canvas.effectiveAppear() != .random)
        #expect(canvas.config.border.effect != .random)
    }
}
