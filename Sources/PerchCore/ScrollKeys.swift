import Foundation

/// The keys of scroll mode: vim's motions, with a count before them.
public struct ScrollKeys: KeyVocabulary {
    public enum Motion: Sendable, Equatable {
        case notchDown, notchUp
        case halfDown, halfUp
        case pageDown, pageUp
        case top, bottom
    }

    public enum Action: Sendable, Equatable {
        case scroll(Motion, count: Int)
    }

    /// So that a typo (`999999j`) cannot start an endless scroll.
    static let maxCount = 200
    /// The longest gap between the two presses of `gg`.
    static let chordWindow: TimeInterval = 0.5

    /// 0 while no count is typed.
    private var count = 0
    private var lastG: TimeInterval?

    public init() {}

    public mutating func press(_ key: KeyPress) -> KeyReply<Action> {
        // Alt is in no motion. Without this, matching by `bare` would take
        // Alt+j for `j`.
        guard !key.holds(.maskAlternate), let ch = key.bare.first else { return .leave }
        if key.holds(.maskShift) {
            return ch == "g" ? run(.bottom) : .leave
        }
        // As in vim, a leading `0` is no count.
        if ch.isASCII, let digit = ch.wholeNumberValue, digit > 0 || count > 0 {
            count = min(count * 10 + digit, Self.maxCount)
            return .swallow
        }
        switch ch {
        case "j": return run(.notchDown)
        case "k": return run(.notchUp)
        case "d": return run(.halfDown)
        case "u": return run(.halfUp)
        case "g":
            if let lastG, key.time - lastG < Self.chordWindow {
                self.lastG = nil
                return run(.top)
            }
            lastG = key.time
            return .swallow
        default: return .leave
        }
    }

    public mutating func pressWithControl(_ key: KeyPress) -> KeyReply<Action> {
        guard key.flags.isDisjoint(with: [.maskShift, .maskAlternate]) else { return .leave }
        switch key.bare.first {
        case "d": return run(.halfDown)
        case "u": return run(.halfUp)
        case "f": return run(.pageDown)
        case "b": return run(.pageUp)
        default: return .leave
        }
    }

    /// `gg` and `G` use the count up too, so that it does not reach the next
    /// motion.
    private mutating func run(_ motion: Motion) -> KeyReply<Action> {
        defer { count = 0 }
        return .perform(.scroll(motion, count: max(count, 1)))
    }
}
