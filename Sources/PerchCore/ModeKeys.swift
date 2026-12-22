import CoreGraphics

/// What a mode does with one key event.
public enum KeyReply<Action: Sendable & Equatable>: Sendable, Equatable {
    /// The key means nothing now. The app does not get it.
    case swallow
    /// The event is not the mode's. The app gets it.
    case pass
    case perform(Action)
    /// The action comes from the key, and the app gets the key too.
    case performAndPass(Action)
    /// The mode ends. The app does not get the key.
    case quit
    /// The mode ends, and the app gets the key.
    case leave
    /// Hide the panel (`true`) while the peek key is held, then show it again.
    case peek(Bool)

    public var reachesApp: Bool {
        switch self {
        case .pass, .performAndPass, .leave: true
        case .swallow, .perform, .quit, .peek: false
        }
    }
}

/// The keys that only one mode knows, as a state machine. `ModeKeys` handles
/// the keys that mean the same in every mode before it asks the vocabulary.
public protocol KeyVocabulary: Sendable {
    associatedtype Action: Sendable & Equatable

    /// Whether the peek key peeks now, rather than being a key of the mode.
    var allowsPeek: Bool { get }
    mutating func press(_ key: KeyPress) -> KeyReply<Action>
    /// A press with Ctrl held. Ctrl belongs to the user's own shortcuts, so
    /// the default ends the mode and lets the key through.
    mutating func pressWithControl(_ key: KeyPress) -> KeyReply<Action>
}

extension KeyVocabulary {
    public var allowsPeek: Bool { true }
    public mutating func pressWithControl(_ key: KeyPress) -> KeyReply<Action> { .leave }
}

/// The front stage of every mode's keys: the cancel key, hold-to-peek and
/// Ctrl, in that order, then the mode's own vocabulary.
public struct ModeKeys<Vocabulary: KeyVocabulary>: Sendable {
    public typealias Reply = KeyReply<Vocabulary.Action>

    public var vocabulary: Vocabulary
    private let cancelKey: CGKeyCode
    private let peekKey: CGKeyCode?
    private var peeking = false

    /// `peekKey` is nil in a mode with nothing to hide, and when the config
    /// turns peek off.
    public init(_ vocabulary: Vocabulary, cancelKey: CGKeyCode, peekKey: CGKeyCode? = nil) {
        self.vocabulary = vocabulary
        self.cancelKey = cancelKey
        self.peekKey = peekKey
    }

    public mutating func keyDown(_ key: KeyPress) -> Reply {
        // With any modifier held, so that mashing Esc always works.
        if key.code == cancelKey { return .quit }
        if key.code == peekKey, vocabulary.allowsPeek,
           key.flags.isDisjoint(with: [.maskCommand, .maskAlternate, .maskShift]) {
            // Holding the key repeats its keyDown.
            guard !peeking else { return .swallow }
            peeking = true
            return .peek(true)
        }
        if key.holds(.maskControl) { return vocabulary.pressWithControl(key) }
        return vocabulary.press(key)
    }

    /// Only the release of the peek key is the mode's: its keyDown was
    /// swallowed, so the app must not get a keyUp without one.
    public mutating func keyUp(_ code: CGKeyCode) -> Reply {
        guard peeking, code == peekKey else { return .pass }
        peeking = false
        return .peek(false)
    }
}
