import Foundation

/// The keys of the search modes (search, menu, windows, emoji): type a query,
/// then pick a match by its digit, or the first one by Return.
public struct SearchKeys: KeyVocabulary {
    public enum Action: Sendable, Equatable {
        /// `query` or `matches` changed.
        case refresh
        case pick(UIElement, HintAction)
    }

    /// One match per digit key, `1` to `9`.
    static let maxMatches = 9

    private let elements: [UIElement]
    private let synonyms: [String: [String]]
    public private(set) var query = ""
    public private(set) var matches: [UIElement] = []

    public init(elements: [UIElement], synonyms: [String: [String]]) {
        self.elements = elements
        self.synonyms = synonyms
        rank()
    }

    public mutating func press(_ key: KeyPress) -> KeyReply<Action> {
        if KeyCode.isReturn(key.code) {
            guard let first = matches.first else { return .swallow }
            return .perform(.pick(first, HintAction(flags: key.flags)))
        }
        if key.code == KeyCode.backspace {
            _ = query.popLast()
            rank()
            return .perform(.refresh)
        }
        // `typed` too: on a layout such as AZERTY a digit needs Shift. A
        // digit that no match answers to is text, so "v2" can be typed.
        for text in [key.bare, key.typed] {
            if let digit = text.first?.wholeNumberValue,
               digit >= 1, digit <= matches.count {
                return .perform(.pick(matches[digit - 1], HintAction(flags: key.flags)))
            }
        }
        // A dead key types nothing yet.
        guard let ch = key.typed.first else { return .swallow }
        guard ch.isLetter || ch.isNumber || ch.isPunctuation || ch.isSymbol || ch == " "
        else { return .leave }
        query.append(ch)
        rank()
        return .perform(.refresh)
    }

    private mutating func rank() {
        // Words are ANDed: "f b" matches "Foo Bar" and not "foobar".
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        matches = SearchFilter
            .rank(tokens: tokens, elements: elements, synonyms: synonyms)
            .prefix(Self.maxMatches).map(\.element)
    }
}
