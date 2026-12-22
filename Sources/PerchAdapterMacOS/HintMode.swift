import Foundation
import PerchCore

/// Hint mode and the modes that share its overlay (regional, vision): the
/// pills stay up until a label resolves, a key misses, or the user cancels.
/// `HintKeys` decides, `OverlayWindow` draws, and this class joins the two
/// and runs the clock of the chord wait.
@MainActor
public final class HintMode: ModeSession {

    /// Which verb ends this mode when it is used again.
    public enum Kind: Sendable {
        case hint
        case regional
    }

    public let kind: Kind
    public let name = "overlay"
    public let onEnd: (any ModeSession) -> Void
    public let tap: ModeKeyTap<HintKeys>

    /// The action was handed over. Until the match effect ends the mode still
    /// holds the keys, but for the user it is done.
    public private(set) var isResolved = false

    private let hints: [Hint]
    private let bundleID: String?
    private let chordTimeout: Duration
    private let overlay: OverlayWindow
    private let sound: SoundPlayer?
    private let onResolve: (Hint, HintAction) -> Void
    private var chordWait: Task<Void, Never>?
    /// The match effect plays, and the overlay hides itself after it.
    private var isFading = false

    /// `bundleID` is the app that the hints were read from, for its overrides.
    public init(
        kind: Kind,
        hints: [Hint],
        bundleID: String?,
        config: PerchConfig,
        overlay: OverlayWindow,
        sound: SoundPlayer?,
        onResolve: @escaping (Hint, HintAction) -> Void,
        onEnd: @escaping (any ModeSession) -> Void
    ) {
        self.kind = kind
        self.hints = hints
        self.bundleID = bundleID
        self.chordTimeout = .milliseconds(max(50, config.chord.timeoutMs))
        self.overlay = overlay
        self.sound = sound
        self.onResolve = onResolve
        self.onEnd = onEnd
        self.tap = ModeKeyTap(
            HintKeys(
                hints: hints,
                resolvesUnique: config.behavior.effectiveAutoClickOnUnique(for: bundleID),
                chordLeader: config.chord.leader),
            cancelKey: config.hotkey.cancel,
            peekKey: config.overlay.peekKey,
            onModifiers: { overlay.setModifierFlags($0) })
    }

    public func open() {
        overlay.show(hints: hints, bundleID: bundleID)
    }

    public func close() {
        chordWait?.cancel()
        if !isFading { overlay.hide() }
    }

    public func peek(_ hidden: Bool) {
        overlay.peek(hidden)
    }

    public func perform(_ action: HintKeys.Action) {
        chordWait?.cancel()
        let keys = tap.vocabulary
        switch action {
        case .narrow:
            overlay.present(hints: keys.surviving, typed: keys.typed)
        case .miss:
            sound?.playUnmatch()
            overlay.playMiss(typed: keys.typed) { [weak self] in self?.end() }
        case .awaitLeader(let hint):
            // Only the picked pill stays, with its whole label lit.
            overlay.present(hints: [hint], typed: hint.keys)
            log.line("overlay: chord wait → \(hint.keys)")
            startChordWait()
        case .awaitChord:
            startChordWait()
        case .resolve(let hint, let action):
            resolve(hint, action)
        }
    }

    /// The action runs before the match effect, so the effect never delays
    /// the click.
    private func resolve(_ hint: Hint, _ action: HintAction) {
        log.line("overlay: \(hint.keys) → \(action.rawValue)")
        sound?.playMatch()
        isResolved = true
        guard overlay.playsMatch else {
            end()
            onResolve(hint, action)
            return
        }
        isFading = true
        onResolve(hint, action)
        overlay.playMatch(winning: hint) { [weak self] in self?.end() }
    }

    private func startChordWait() {
        chordWait = Task { [weak self, chordTimeout] in
            try? await Task.sleep(for: chordTimeout)
            guard !Task.isCancelled, let self,
                  let action = self.tap.vocabulary.timeOut()
            else { return }
            self.perform(action)
        }
    }
}
