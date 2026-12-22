// The hint overlay: a translucent panel with one pill per hint. It draws
// what `HintMode` tells it to and knows no key. Lives in the adapter layer
// rather than a separate View module — perch has a single on-screen
// surface and Core stays UI-free (same reasoning stroke uses for
// `GestureOverlay`).
//
// One instance serves every activation. It never activates perch and never
// takes key focus: the app under it stays frontmost, so the AXPress on
// resolve lands without any focus dance.
//
// Visual design ported from stroke's `GestureOverlay.swift`:
//   - NSVisualEffectView (.hudWindow, .behindWindow), masked to the
//     union of pill rounded rects so only the pills are frosted,
//     not the whole screen
//   - 10pt corner radius, 1pt hair border at white α=0.18, accent
//     2pt border for matched pills
//   - Monospaced 14pt semibold labels, 12 × 9pt padding
//   - 150ms 0.85→1.0 ease-out cubic scale-in on appear
//   - NSShadow glow (blur 7pt, accent α=0.5) on matched pills
//   - 200ms accent-red flash on a missed keypress before dismiss
//   - All effects opt-out via `[overlay].anim-enabled = false`

import AppKit
import CoreGraphics
import Foundation
import PerchCore

@MainActor
public final class OverlayWindow {

    private let panel: NSPanel
    private let canvas: OverlayCanvas
    private var config: PerchConfig
    /// Counts the calls of `show`. An effect that ends after the overlay was
    /// shown again must not hide it.
    private var showing = 0

    public init(config: PerchConfig) {
        self.config = config

        // NSPanel rather than NSWindow because non-activating
        // panels do not steal focus from the frontmost app — perch
        // needs that frontmost app to remain key so AXPress works
        // immediately on dismissal.
        //
        // Panel covers the UNION of every screen frame, not just
        // NSScreen.main. AX element positions arrive in CG global
        // coords (anchored to the primary display's top-left), so
        // a pill for a Chrome window living on a secondary screen
        // has a canvas-local X past the main screen's width — if
        // the canvas only covered main, that pill would fall off
        // the right edge. The union panel is the only honest fit.
        let frame = OverlayCoords.unionFrame()
        let p = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [
            .canJoinAllSpaces, .stationary, .ignoresCycle,
            .fullScreenAuxiliary,
        ]

        let cv = OverlayCanvas(
            frame: NSRect(origin: .zero, size: frame.size),
            config: config)
        cv.unionFrame = frame
        cv.primaryHeight = OverlayCoords.primaryHeight()
        p.contentView = cv
        self.panel = p
        self.canvas = cv
    }

    public func updateConfig(_ cfg: PerchConfig) {
        self.config = cfg
        canvas.updateConfig(cfg)
    }

    /// Show every hint. `bundleID` is the app that they were read from, for
    /// its effect overrides.
    func show(hints: [Hint], bundleID: String?) {
        showing += 1
        canvas.beginActivation(bundleID: bundleID)

        // Re-evaluate the screen union every show() so a display
        // disconnect / reconnect between shows is reflected.
        let union = OverlayCoords.unionFrame()
        let primaryH = OverlayCoords.primaryHeight()
        panel.setFrame(union, display: false)
        canvas.frame = NSRect(origin: .zero, size: union.size)
        canvas.unionFrame = union
        canvas.primaryHeight = primaryH
        log.line("overlay: union=\(OverlayCoords.rectString(union)) "
                 + "primaryH=\(Int(primaryH)) "
                 + "screens=\(NSScreen.screens.count)")

        canvas.present(hints: hints, typed: "")
        canvas.startBorderCycle()
        // .orderFrontRegardless paints the panel without activating
        // perch — the underlying app stays key, its caret keeps
        // blinking, and we avoid the "focus jumped out from under
        // me" experience after AXPress.
        panel.orderFrontRegardless()
    }

    /// Draw the hints that are left after `typed`.
    func present(hints: [Hint], typed: String) {
        canvas.present(hints: hints, typed: typed)
    }

    /// Hide the panel while the user looks at what is under it.
    func peek(_ hidden: Bool) {
        if hidden {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func setModifierFlags(_ flags: CGEventFlags) {
        canvas.setModifierFlags(flags)
    }

    func hide() {
        canvas.stopBorderCycle()
        panel.orderOut(nil)
        canvas.clear()
    }

    /// Flash the pills red for 200 ms, with the `unmatch` effect on top, then
    /// hide. `typed` holds the key that missed. With animations off it hides
    /// at once.
    func playMiss(typed: String, completion: @escaping () -> Void) {
        guard config.overlay.animEnabled else { return completion() }
        canvas.flashMiss(typed: typed)
        canvas.animateUnmatch(
            kind: canvas.effectiveUnmatch(),
            intensity: config.effect.intensity,
            completion: hiding(completion))
    }

    /// Whether a resolved hint gets a `match` effect.
    var playsMatch: Bool {
        config.overlay.animEnabled && canvas.effectiveMatch() != .off
    }

    /// Play the `match` effect on the winning pill, then hide.
    func playMatch(winning hint: Hint, completion: @escaping () -> Void) {
        canvas.animateMatch(
            winning: hint,
            kind: canvas.effectiveMatch(),
            intensity: config.effect.intensity,
            completion: hiding(completion))
    }

    /// The end of an effect: hide, unless the overlay was shown again.
    private func hiding(_ completion: @escaping () -> Void) -> () -> Void {
        { [weak self, showing] in
            guard let self, self.showing == showing else { return }
            self.hide()
            completion()
        }
    }
}
