// The overlay of the modes that put a pill on each target: hint mode and the
// grid. It draws what the mode tells it to and knows no key. In the adapter
// and not in a module of its own: perch has a single surface on the screen
// besides the search mode's (the same reasoning as stroke's `GestureOverlay`).
//
// One instance serves every activation. It never activates perch and never
// takes key focus: the app under it stays frontmost, so the AXPress on
// resolve lands without any focus dance.

import AppKit
import CoreGraphics
import Foundation
import PerchCore
import ThemeKitUI

/// One panel per display, because macOS draws a panel on one display only.
@MainActor
public final class OverlayWindow {

    private var config: PerchConfig
    /// What is up, nil when nothing is.
    private(set) var scene: OverlayScene?
    /// Counts the activations, so that a mode can tell its own from the next.
    private(set) var activation = 0
    /// Counts the pictures, for `OverlayView`.
    private var drawing = 0
    private var bundleID: String?
    private var panels: [(display: OverlayArea, shell: OverlayShell<OverlayView>)] = []
    /// Waits for the last effect. The end of one activation's effect must not
    /// take down the next, so whatever comes up cancels it.
    private var ending: Task<Void, Never>?
    private var isPeeking = false
    private var modifiers: CGEventFlags = []
    private var badgeVerb: (CGEventFlags) -> String = { _ in "" }
    private var displayChanges: (any NSObjectProtocol)?

    public init(config: PerchConfig) {
        self.config = config
        displayChanges = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaysChanged() }
        }
    }

    isolated deinit {
        displayChanges.map(NotificationCenter.default.removeObserver)
        ending?.cancel()
        for panel in panels { panel.shell.hide() }
    }

    /// Draws what is up with the new config, too.
    public func updateConfig(_ config: PerchConfig) {
        self.config = config
        let rolled = config.rolledForActivation()
        scene?.restyle(OverlayLook(rolled), OverlayEffects(rolled, bundleID: bundleID), now: now)
        updateBadge()
        draw()
    }

    /// Start an activation. `bundleID` is the app whose overrides apply, nil
    /// for none. `badgeVerb` says what the held modifiers do in this mode.
    func show(
        _ hints: [Hint], placement: PillPlacement, bundleID: String?,
        badgeVerb: @escaping (CGEventFlags) -> String
    ) {
        ending?.cancel()
        activation += 1
        isPeeking = false
        self.bundleID = bundleID
        self.badgeVerb = badgeVerb
        // One that was released with no mode up is not held any more.
        modifiers.formIntersection(CGEventSource.flagsState(.combinedSessionState))
        // Rolled once, so that no frame of the activation shows another kind.
        let rolled = config.rolledForActivation()
        scene = OverlayScene(
            hints, look: OverlayLook(rolled),
            effects: OverlayEffects(rolled, bundleID: bundleID),
            placement: placement, now: now)
        updateBadge()
        arrange()
        draw()
        raise()
        log.line("overlay: \(hints.count) pill(s), " + panels.map {
            "\(scene?.part(on: $0.display.cgFrame).count ?? 0) on "
                + OverlayCoords.rectString($0.display.cgFrame)
        }.joined(separator: ", "))
    }

    /// Other hints in the same activation, which come up as the first did.
    func replace(_ hints: [Hint]) {
        scene?.appear(hints, now: now)
        draw()
    }

    /// The hints that are left once `typed` is typed.
    func present(_ hints: [Hint], typed: String) {
        scene?.narrow(to: hints, typed: typed, now: now)
        draw()
    }

    /// While `hidden`, the user sees what is under the overlay.
    func peek(_ hidden: Bool) {
        guard scene != nil else { return }
        isPeeking = hidden
        raise()
    }

    /// The modifiers that are held now, for the badge.
    func setModifierFlags(_ flags: CGEventFlags) {
        modifiers = flags
        updateBadge()
        draw()
    }

    func hide() {
        ending?.cancel()
        scene = nil
        draw()
        for panel in panels { panel.shell.hide() }
    }

    /// Flash red and move as `unmatch` says, then hide and call `completion`.
    func playMiss(completion: @escaping () -> Void) {
        scene?.miss(now: now)
        end(completion)
    }

    /// Whether a match has an effect to wait for.
    var playsMatch: Bool { scene.map { $0.effects.match != .off } ?? false }

    /// Play the effect of the picked pill, then hide.
    func playMatch(_ hint: Hint) {
        scene?.match(hint, now: now)
        end {}
    }

    private func end(_ completion: @escaping () -> Void) {
        draw()
        let wait = (scene?.endsAt ?? now) - now
        guard wait > 0 else {
            hide()
            return completion()
        }
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.hide()
            completion()
        }
    }

    // MARK: - Panels

    /// The clock of `OverlayView`.
    private var now: Double { Date.timeIntervalSinceReferenceDate }

    private func updateBadge() {
        scene?.badge = config.overlay.modifierBadge.text(for: modifiers, verb: badgeVerb)
    }

    /// Have one panel for each display, at its place.
    private func arrange() {
        let displays = OverlayCoords.displays()
        for panel in panels.dropFirst(displays.count) { panel.shell.hide() }
        panels = displays.enumerated().map { i, display in
            (display, i < panels.count ? panels[i].shell : OverlayShell(rootView: OverlayView(scene: nil)))
        }
    }

    private func draw() {
        drawing += 1
        for panel in panels {
            panel.shell.rootView = OverlayView(
                scene: scene?.part(on: panel.display.cgFrame), drawing: drawing)
        }
    }

    private func raise() {
        for panel in panels {
            if isPeeking {
                panel.shell.hide()
            } else {
                panel.shell.show(at: panel.display.appKitFrame)
            }
        }
    }

    /// A display came, went or moved.
    private func displaysChanged() {
        guard scene != nil else { return }
        arrange()
        draw()
        raise()
        log.line("overlay: displays changed → " + panels.map {
            OverlayCoords.rectString($0.display.cgFrame)
        }.joined(separator: ", "))
    }
}
