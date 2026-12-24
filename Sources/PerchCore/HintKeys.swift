import Foundation

/// The keys of hint mode and of the modes that share its overlay: type a
/// label, narrow the pills, resolve one, and optionally wait for a chord.
public struct HintKeys: KeyVocabulary {
    public enum Action: Sendable, Equatable {
        /// `surviving` or `typed` changed.
        case narrow
        /// The key matches no label. The mode is over once its flash ends.
        case miss
        case resolve(Hint, HintAction)
        /// The hint is picked. Wait for the chord leader, or press it when
        /// the wait times out.
        case awaitLeader(Hint)
        /// The leader was typed. Wait again, for the chord's letter.
        case awaitChord
    }

    /// `[chord]` (issue #57): the letter after the leader. `m` / `h` click
    /// with Cmd / Shift held (`s` was taken, and `h` is on the home row).
    static let chordActions: [Character: HintAction] = [
        "c": .copyTitle,
        "o": .revealInFinder,
        "u": .copyURL,
        "s": .speakTitle,
        "m": .synthCmdClick,
        "h": .synthShiftClick,
        "d": .doubleClick,
        "t": .tripleClick,
        "g": .nestedGrid,
    ]

    private enum Phase: Sendable {
        case typing
        case leader(Hint)
        case chord(Hint)
        /// Resolved, or missed. After a miss the mode keeps the keyboard while
        /// the pills are red, so that the rest of a wrong label does not reach
        /// the app.
        case over
    }

    private let hints: [Hint]
    private let resolvesUnique: Bool
    private let chordLeader: String
    private var phase = Phase.typing
    public private(set) var typed = ""

    /// `resolvesUnique` is `auto-click-on-unique` for the app; an empty
    /// `chordLeader` turns the chord wait off.
    public init(hints: [Hint], resolvesUnique: Bool, chordLeader: String) {
        self.hints = hints
        self.resolvesUnique = resolvesUnique
        self.chordLeader = chordLeader
    }

    public var surviving: [Hint] { Labeler.filter(hints: hints, prefix: typed) }

    public var allowsPeek: Bool {
        if case .typing = phase { true } else { false }
    }

    public mutating func press(_ key: KeyPress) -> KeyReply<Action> {
        // A held letter is not two letters of a label.
        guard !key.isRepeat else { return .swallow }
        switch phase {
        case .typing:
            return type(key)
        case .leader(let hint):
            // `typed` too: the leader may be a character that needs Shift.
            guard [key.typed, key.bare].contains(where: { $0.first.map(String.init) == chordLeader })
            else { return .performAndPass(resolve(hint, .press)) }
            phase = .chord(hint)
            return .perform(.awaitChord)
        case .chord(let hint):
            guard let action = key.bare.first.flatMap({ Self.chordActions[$0] })
            else { return .performAndPass(resolve(hint, .press)) }
            return .perform(resolve(hint, action))
        case .over:
            return .swallow
        }
    }

    public mutating func pressWithControl(_ key: KeyPress) -> KeyReply<Action> {
        switch phase {
        case .leader(let hint), .chord(let hint):
            .performAndPass(resolve(hint, .press))
        case .typing, .over:
            .leave
        }
    }

    /// The chord wait ran out: press the picked hint. Nil when nothing waits.
    public mutating func timeOut() -> Action? {
        switch phase {
        case .leader(let hint), .chord(let hint): resolve(hint, .press)
        case .typing, .over: nil
        }
    }

    private mutating func type(_ key: KeyPress) -> KeyReply<Action> {
        if key.code == KeyCode.backspace {
            _ = typed.popLast()
            return .perform(.narrow)
        }
        // A key that is no letter (arrow, F-key, digit) misses too: a modal
        // overlay that ignores a key gives the user no clue.
        guard let letter = key.bare.first, letter.isLetter else { return miss() }
        typed.append(letter)
        let left = surviving
        if left.isEmpty { return miss() }
        let picked = resolvesUnique && left.count == 1
            ? left[0]
            : Labeler.resolve(hints: hints, keys: typed)
        guard let picked else { return .perform(.narrow) }
        let action = HintAction(flags: key.flags)
        // The chord is the way to choose an action without a modifier, so a
        // modifier skips it.
        if action == .press, !chordLeader.isEmpty {
            phase = .leader(picked)
            return .perform(.awaitLeader(picked))
        }
        return .perform(resolve(picked, action))
    }

    private mutating func miss() -> KeyReply<Action> {
        phase = .over
        return .perform(.miss)
    }

    private mutating func resolve(_ hint: Hint, _ action: HintAction) -> Action {
        phase = .over
        return .resolve(hint, action)
    }
}
