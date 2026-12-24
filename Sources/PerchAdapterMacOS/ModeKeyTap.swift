import CoreGraphics
import PerchCore

/// The keyboard of one mode: installs and removes the `KeyTap`, and runs
/// every event through the mode's `ModeKeys`. One per activation of a mode.
@MainActor
public final class ModeKeyTap<Vocabulary: KeyVocabulary> {
    public typealias Reply = KeyReply<Vocabulary.Action>

    private var keys: ModeKeys<Vocabulary>
    private let peekKey: CGKeyCode?
    private let onModifiers: ((CGEventFlags) -> Void)?
    private let source: any KeyEventSource
    private(set) var isInstalled = false
    /// The mode is over and keeps the keyboard for the next one.
    private(set) var isHolding = false

    /// `cancelKey` and `peekKey` are key names from the config. `onModifiers`
    /// follows the held modifiers.
    init(
        _ vocabulary: Vocabulary,
        cancelKey: String,
        peekKey: String = "",
        onModifiers: ((CGEventFlags) -> Void)? = nil,
        source: any KeyEventSource = KeyTap()
    ) {
        let peek = Self.resolvePeekKeyCode(peekKey)
        self.keys = ModeKeys(
            vocabulary, cancelKey: Self.resolveCancelKeyCode(cancelKey), peekKey: peek)
        self.peekKey = peek
        self.onModifiers = onModifiers
        self.source = source
    }

    /// A tap that nobody owns would keep the keyboard.
    isolated deinit { if isInstalled { source.uninstall() } }

    var vocabulary: Vocabulary {
        get { keys.vocabulary }
        set { keys.vocabulary = newValue }
    }

    /// `answer` gets the reply to each event. False when the tap cannot be
    /// created, which usually means that the Accessibility grant is missing.
    func install(answer: @escaping @MainActor (Reply) -> Void) -> Bool {
        var handlers = KeyHandlers(
            keyDown: { [weak self] key in
                guard let self else { return (true, {}) }
                let reply = self.keys.keyDown(key)
                return (reply.reachesApp, { answer(reply) })
            },
            gaveUp: { answer(.quit) })
        if let peekKey {
            handlers.release = (peekKey, { [weak self] in
                guard let self else { return true }
                let reply = self.keys.keyUp(peekKey)
                answer(reply)
                return reply.reachesApp
            })
        }
        if onModifiers != nil {
            handlers.modifiers = { [weak self] in self?.onModifiers?($0) }
        }
        isInstalled = source.install(handlers)
        return isInstalled
    }

    func hold() {
        source.hold()
        isHolding = true
    }

    func uninstall() {
        source.uninstall()
        isInstalled = false
        isHolding = false
    }

    /// An unknown name falls back to Esc: a typo in the config must not leave
    /// a mode without a way out.
    static func resolveCancelKeyCode(_ name: String) -> CGKeyCode {
        if let code = HotkeyMonitor.keyCode(for: name) { return CGKeyCode(code) }
        log.line("keys: unknown cancel key \"\(name)\" — using esc")
        return KeyCode.escape
    }

    /// An empty or unknown name turns peek off: a peek key that the user did
    /// not ask for would surprise more than none.
    static func resolvePeekKeyCode(_ name: String) -> CGKeyCode? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let code = HotkeyMonitor.keyCode(for: trimmed) { return CGKeyCode(code) }
        log.line("keys: unknown peek key \"\(name)\" — disabled")
        return nil
    }
}
