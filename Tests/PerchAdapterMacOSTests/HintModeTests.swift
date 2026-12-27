import AppKit
import PerchCore
import Testing
@testable import PerchAdapterMacOS

/// What a hint mode leaves behind when another activation follows it. Both
/// share one `OverlayWindow`. The keys go straight to the vocabulary, since
/// a test has no event tap. The hint is off every screen.
@MainActor
@Suite(.serialized)
struct HintModeTests {

    private final class Resolved {
        var actions: [HintAction] = []
    }

    private let resolved = Resolved()
    private let hint = Hint(keys: "a", element: UIElement(
        id: "1", role: "Button", label: "",
        frame: CGRect(x: -90_000, y: -90_000, width: 10, height: 10)))

    private func mode(_ config: PerchConfig, _ overlay: OverlayWindow) -> HintMode {
        HintMode(
            hints: [hint], bundleID: nil, config: config, overlay: overlay, sound: nil,
            onResolve: { [resolved] in resolved.actions.append($1) },
            onEnd: { _ in })
    }

    private func press(_ mode: HintMode, _ flags: CGEventFlags = []) {
        let reply = mode.tap.vocabulary.press(
            KeyPress(code: 0, flags: flags, typed: "a", bare: "a"))
        if case .perform(let action) = reply { mode.perform(action) }
    }

    @Test func theChordWaitEndsWithItsMode() async throws {
        let config = decoded("""
            [chord]
            leader = ","
            timeout-ms = 50
            """)
        let overlay = OverlayWindow(config: config)

        let cancelled = mode(config, overlay)
        cancelled.open()
        press(cancelled)
        cancelled.close()
        try await Task.sleep(for: .milliseconds(200))
        #expect(resolved.actions.isEmpty)

        let waiting = mode(config, overlay)
        waiting.open()
        press(waiting)
        // Not a sleep of its own: on a loaded host both can end at once.
        let limit = ContinuousClock.now + .seconds(60)
        while resolved.actions.isEmpty, .now < limit { try await Task.sleep(for: .milliseconds(5)) }
        #expect(resolved.actions == [.press])
        overlay.hide()
    }

    /// `--activate` while the pills are red starts anew.
    @Test func aMissIsOverBeforeItsFlashIs() {
        let overlay = OverlayWindow(config: .default)
        let mode = mode(.default, overlay)
        mode.open()
        #expect(!mode.isOver)
        mode.perform(.miss)
        #expect(mode.isOver && overlay.scene != nil)
        overlay.hide()
    }

    @Test func aMatchEffectDoesNotHideTheNextActivation() async throws {
        let config = decoded("""
            [overlay.effect]
            match = "fade"
            """)
        let overlay = OverlayWindow(config: config)

        let first = mode(config, overlay)
        first.open()
        press(first, [.maskCommand, .maskShift])
        #expect(resolved.actions == [.pressContinuous])
        first.close()
        mode(config, overlay).open()
        try await Task.sleep(for: .milliseconds(400))
        #expect(overlay.scene != nil)
        overlay.hide()
    }
}
