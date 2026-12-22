import CoreGraphics
import Testing
@testable import PerchCore

struct ScrollKeysTests {

    /// Through `ModeKeys`, because Ctrl is one of scroll mode's own keys.
    private var keys = ModeKeys(ScrollKeys(), cancelKey: KeyCode.escape)

    private func scrolls(_ motion: ScrollKeys.Motion, _ count: Int = 1) -> KeyReply<ScrollKeys.Action> {
        .perform(.scroll(motion, count: count))
    }

    @Test(arguments: [
        ("j", [], .notchDown), ("k", [], .notchUp),
        ("d", [], .halfDown), ("u", [], .halfUp),
        // Ctrl turns the letter into a control character.
        ("d", .maskControl, .halfDown), ("u", .maskControl, .halfUp),
        ("f", .maskControl, .pageDown), ("b", .maskControl, .pageUp),
        ("g", .maskShift, .bottom),
    ] as [(Character, CGEventFlags, ScrollKeys.Motion)])
    mutating func aMotionKeyScrolls(_ ch: Character, _ flags: CGEventFlags, _ want: ScrollKeys.Motion) {
        #expect(keys.keyDown(.us(ch, flags)) == scrolls(want))
    }

    @Test mutating func aCountRepeatsTheNextMotionOnly() {
        for ch in "120" { #expect(keys.keyDown(.us(ch)) == .swallow) }
        #expect(keys.keyDown(.us("j")) == scrolls(.notchDown, 120))
        #expect(keys.keyDown(.us("j")) == scrolls(.notchDown))
        _ = keys.keyDown(.us("3"))
        #expect(keys.keyDown(.us("d", .maskControl)) == scrolls(.halfDown, 3))
    }

    @Test(arguments: ["201", "999999", String(repeating: "9", count: 40)])
    mutating func theCountStopsAt200(_ digits: String) {
        for ch in digits { _ = keys.keyDown(.us(ch)) }
        #expect(keys.keyDown(.us("j")) == scrolls(.notchDown, 200))
    }

    @Test mutating func ggWithinTheWindowGoesToTheTop() {
        _ = keys.keyDown(.us("5"))
        #expect(keys.keyDown(.us("g", at: 10)) == .swallow)
        #expect(keys.keyDown(.us("g", at: 10.4)) == scrolls(.top, 5))
        #expect(keys.keyDown(.us("g", at: 10.5)) == .swallow)
        #expect(keys.keyDown(.us("g", at: 11.1)) == .swallow)
        #expect(keys.keyDown(.us("g", at: 11.2)) == scrolls(.top))
    }

    /// Alt+j types `∆` and is no motion, though its bare letter is `j`.
    @Test(arguments: [
        .us("x"), .us("0"), .us("f"), .code(KeyCode.left),
        .us("j", .maskAlternate), .us("5", .maskAlternate), .us("d", [.maskControl, .maskAlternate]),
        .us("j", .maskShift), .us("5", .maskShift), .us("d", [.maskControl, .maskShift]),
        .us("c", .maskControl), .us("j", .maskControl),
    ] as [KeyPress])
    mutating func anyOtherKeyLeaves(_ key: KeyPress) {
        #expect(keys.keyDown(key) == .leave)
    }
}
