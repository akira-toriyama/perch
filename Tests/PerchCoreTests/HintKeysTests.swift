import CoreGraphics
import Testing
@testable import PerchCore

struct HintKeysTests {

    private static func hint(_ keys: String) -> Hint {
        Hint(keys: keys, element: UIElement(id: keys, role: "Button", label: keys, frame: .zero))
    }

    private let a = hint("a"), s = hint("s"), ja = hint("ja"), js = hint("js"), ka = hint("ka")

    private func keys(unique: Bool = false, leader: String = "") -> HintKeys {
        HintKeys(hints: [a, s, ja, js, ka], resolvesUnique: unique, chordLeader: leader)
    }

    // MARK: labels

    @Test func aWholeLabelResolves() {
        var one = keys()
        #expect(one.press(.us("a")) == .perform(.resolve(a, .press)))
        var two = keys()
        #expect(two.press(.us("j")) == .perform(.narrow))
        #expect(two.surviving == [ja, js])
        #expect(two.press(.us("s")) == .perform(.resolve(js, .press)))
    }

    @Test func aUniquePrefixResolvesOnlyWhenConfigured() {
        var off = keys(unique: false)
        #expect(off.press(.us("k")) == .perform(.narrow))
        var on = keys(unique: true)
        #expect(on.press(.us("k")) == .perform(.resolve(ka, .press)))
    }

    /// Option turns the label's letter into another character on every layout
    /// that has one there (`å` for `a` on US), and the label must resolve
    /// nevertheless.
    @Test(arguments: [
        (.maskAlternate, .focus),
        (.maskShift, .rightClick),
        (.maskCommand, .copyTitle),
        ([.maskCommand, .maskShift], .pressContinuous),
    ] as [(CGEventFlags, HintAction)])
    func aModifierOnTheResolvingKeySelectsTheAction(_ flags: CGEventFlags, _ want: HintAction) {
        var one = keys()
        #expect(one.press(.us("a", flags)) == .perform(.resolve(a, want)))
        var two = keys()
        two.type("j")
        #expect(two.press(.us("s", flags)) == .perform(.resolve(js, want)))
    }

    @Test func backspaceRemovesOneLetter() {
        var keys = keys()
        keys.type("j")
        #expect(keys.press(.code(KeyCode.backspace)) == .perform(.narrow))
        #expect(keys.typed.isEmpty)
        #expect(keys.surviving.count == 5)
        #expect(keys.press(.code(KeyCode.backspace)) == .perform(.narrow))
        #expect(keys.press(.us("a")) == .perform(.resolve(a, .press)))
    }

    /// A letter that is held down is one letter, and not the label `jj`.
    @Test func aHeldKeyIsPressedOnce() {
        var keys = HintKeys(
            hints: [a, ja, Self.hint("jj")], resolvesUnique: false, chordLeader: ",")
        #expect(keys.press(.us("j")) == .perform(.narrow))
        #expect(keys.press(.us("j").again) == .swallow)
        #expect(keys.press(.us("a")) == .perform(.awaitLeader(ja)))
        #expect(keys.press(.us("a").again) == .swallow)
        #expect(keys.press(.us(",")) == .perform(.awaitChord))
        #expect(keys.press(.us(",").again) == .swallow)
        #expect(keys.press(.us("c")) == .perform(.resolve(ja, .copyTitle)))
    }

    @Test func aLetterOfNoLabelMissesAndStaysInTyped() {
        var keys = keys()
        keys.type("j")
        #expect(keys.press(.us("x")) == .perform(.miss))
        #expect(keys.typed == "jx")
    }

    @Test(arguments: [.code(KeyCode.left), .us("5"), .us(","), KeyPress(code: 0, typed: "", bare: "")] as [KeyPress])
    func aKeyThatIsNoLetterMisses(_ key: KeyPress) {
        var keys = keys()
        #expect(keys.press(key) == .perform(.miss))
    }

    /// While the last effect plays, the mode still holds the keys.
    @Test func afterItIsOverEveryKeyIsSwallowedAndCtrlLeaves() {
        for last in ["a", "x"] as [Character] {
            var keys = keys()
            keys.type(String(last))
            #expect(keys.press(.us("s")) == .swallow)
            #expect(keys.press(.code(KeyCode.left)) == .swallow)
            #expect(!keys.allowsPeek)
            #expect(keys.timeOut() == nil)
            #expect(keys.pressWithControl(.us("c", .maskControl)) == .leave)
        }
    }

    // MARK: chord

    @Test func aBareResolveWaitsForTheChord() {
        var keys = keys(leader: ",")
        #expect(keys.press(.us("a")) == .perform(.awaitLeader(a)))
        #expect(!keys.allowsPeek)
        #expect(keys.press(.us(",")) == .perform(.awaitChord))
        #expect(keys.press(.us("c")) == .perform(.resolve(a, .copyTitle)))
        #expect(keys.timeOut() == nil)
    }

    @Test(arguments: [
        ("c", .copyTitle), ("o", .revealInFinder), ("u", .copyURL), ("s", .speakTitle),
        ("m", .synthCmdClick), ("h", .synthShiftClick), ("d", .doubleClick),
        ("t", .tripleClick), ("g", .nestedGrid),
    ] as [(Character, HintAction)])
    func theChordLetterSelectsTheAction(_ letter: Character, _ want: HintAction) {
        for flags in [[], .maskShift, .maskAlternate] as [CGEventFlags] {
            var keys = keys(leader: ",")
            keys.type("a,")
            #expect(keys.press(.us(letter, flags)) == .perform(.resolve(a, want)))
        }
    }

    @Test func aModifierSkipsTheChordWait() {
        var keys = keys(leader: ",")
        #expect(keys.press(.us("a", .maskShift)) == .perform(.resolve(a, .rightClick)))
    }

    /// `?` is Shift+/ on a US layout.
    @Test func theLeaderMayNeedShift() {
        var keys = keys(leader: "?")
        keys.type("a")
        let key = KeyPress(code: 44, flags: .maskShift, typed: "?", bare: "/")
        #expect(keys.press(key) == .perform(.awaitChord))
    }

    @Test func anyOtherKeyOfTheWaitPressesAndReachesTheApp() {
        for typed in ["a", "a,"] {
            for key in [.us("x"), .us("1"), .code(KeyCode.space)] as [KeyPress] {
                var keys = keys(leader: ",")
                keys.type(typed)
                #expect(keys.press(key) == .performAndPass(.resolve(a, .press)))
            }
            var keys = keys(leader: ",")
            keys.type(typed)
            #expect(keys.pressWithControl(.us("c", .maskControl)) == .performAndPass(.resolve(a, .press)))
        }
    }

    @Test func theTimeoutPressesOnce() {
        var idle = keys(leader: ",")
        #expect(idle.timeOut() == nil)
        for typed in ["a", "a,"] {
            var keys = keys(leader: ",")
            keys.type(typed)
            #expect(keys.timeOut() == .resolve(a, .press))
            #expect(keys.timeOut() == nil)
        }
    }
}
