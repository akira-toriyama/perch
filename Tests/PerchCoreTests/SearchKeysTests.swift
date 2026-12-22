import CoreGraphics
import Testing
@testable import PerchCore

struct SearchKeysTests {

    private static func element(_ label: String) -> UIElement {
        UIElement(id: label, role: "Button", label: label, frame: .zero)
    }

    private let elements = ["Save", "Save As", "Select All"].map(element)

    private func keys(_ query: String = "") -> SearchKeys {
        var keys = SearchKeys(elements: elements, synonyms: [:])
        keys.type(query)
        return keys
    }

    @Test func typingNarrowsAndBackspaceWidens() {
        var keys = keys()
        #expect(keys.matches.count == 3)
        #expect(keys.type("save") == .perform(.refresh))
        #expect(keys.matches.count == 2)
        #expect(keys.press(.us(" ")) == .perform(.refresh))
        #expect(keys.query == "save ")
        #expect(keys.press(.code(KeyCode.backspace)) == .perform(.refresh))
        #expect(keys.query == "save")
        for _ in 0..<5 { #expect(keys.press(.code(KeyCode.backspace)) == .perform(.refresh)) }
        #expect(keys.query.isEmpty)
        #expect(keys.matches.count == 3)
    }

    @Test func atMostNineMatches() {
        let many = (0..<20).map { Self.element("Item \($0)") }
        #expect(SearchKeys(elements: many, synonyms: [:]).matches.count == 9)
    }

    /// Shift and Option turn the digit into another character on a US layout
    /// (`!`, `¡`), and the pick must work nevertheless.
    @Test(arguments: [
        ([], .press),
        (.maskShift, .rightClick),
        (.maskAlternate, .focus),
        (.maskCommand, .copyTitle),
        ([.maskCommand, .maskShift], .pressContinuous),
    ] as [(CGEventFlags, HintAction)])
    func aDigitPicksItsMatchWithTheActionOfTheModifiers(_ flags: CGEventFlags, _ want: HintAction) {
        var digit = keys("save")
        let picked = digit.matches
        #expect(digit.press(.us("1", flags)) == .perform(.pick(picked[0], want)))
        #expect(digit.press(.us("2", flags)) == .perform(.pick(picked[1], want)))
        for code in [KeyCode.returnKey, KeyCode.keypadEnter] {
            #expect(digit.press(.code(code, flags)) == .perform(.pick(picked[0], want)))
        }
        #expect(digit.query == "save")
    }

    /// On AZERTY, Shift+`&` types `1`.
    @Test func aDigitThatNeedsShiftPicksToo() {
        var keys = keys()
        let first = keys.matches[0]
        let key = KeyPress(code: 18, flags: .maskShift, typed: "1", bare: "&")
        #expect(keys.press(key) == .perform(.pick(first, .rightClick)))
    }

    /// A digit with no match to pick is text, as the user typed it.
    @Test func aDigitWithNoMatchGoesIntoTheQuery() {
        var beyond = keys("save")
        #expect(beyond.press(.us("5")) == .perform(.refresh))
        #expect(beyond.query == "save5")
        #expect(beyond.matches.isEmpty)
        #expect(beyond.press(.us("1")) == .perform(.refresh))
        #expect(beyond.press(.us("9", .maskShift)) == .perform(.refresh))
        #expect(beyond.query == "save51(")
        var zero = keys()
        #expect(zero.press(.us("0")) == .perform(.refresh))
        #expect(zero.query == "0")
    }

    @Test func returnWithNoMatchDoesNothing() {
        var keys = keys("zzz")
        #expect(keys.press(.code(KeyCode.returnKey)) == .swallow)
    }

    @Test func aDeadKeyDoesNothing() {
        var keys = keys()
        #expect(keys.press(.us("e", .maskAlternate)) == .swallow)
        #expect(keys.query.isEmpty)
    }

    @Test func aKeyThatTypesNoTextLeaves() {
        var keys = keys()
        #expect(keys.press(.code(KeyCode.left)) == .leave)
    }
}
