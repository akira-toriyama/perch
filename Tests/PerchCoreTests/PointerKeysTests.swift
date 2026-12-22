import CoreGraphics
import Testing
@testable import PerchCore

struct PointerKeysTests {

    static let steps: [(CGEventFlags, CGFloat)] = [
        ([], 1), (.maskShift, 10), (.maskAlternate, 100), (.maskCommand, 10_000),
        ([.maskCommand, .maskAlternate, .maskShift], 10_000), ([.maskAlternate, .maskShift], 100),
    ]

    @Test(arguments: steps)
    func anArrowMovesThePointerInBothModes(_ flags: CGEventFlags, _ step: CGFloat) {
        let moves: [(CGKeyCode, CGVector)] = [
            (KeyCode.left, CGVector(dx: -step, dy: 0)), (KeyCode.right, CGVector(dx: step, dy: 0)),
            (KeyCode.up, CGVector(dx: 0, dy: -step)), (KeyCode.down, CGVector(dx: 0, dy: step)),
        ]
        for (code, offset) in moves {
            var nudge = NudgeKeys()
            #expect(nudge.press(.code(code, flags)) == .perform(.move(offset)))
            var drag = DragKeys()
            #expect(drag.press(.code(code, flags)) == .perform(.move(offset)))
        }
    }

    @Test(arguments: [
        ([], .left), (.maskShift, .right), (.maskCommand, .center), ([.maskCommand, .maskShift], .center),
    ] as [(CGEventFlags, CGMouseButton)])
    func nudgeClicksWithTheButtonOfTheModifiers(_ flags: CGEventFlags, _ button: CGMouseButton) {
        for code in [KeyCode.space, KeyCode.returnKey, KeyCode.keypadEnter] {
            var keys = NudgeKeys()
            #expect(keys.press(.code(code, flags)) == .perform(.click(button)))
        }
    }

    @Test func anyOtherKeyLeavesNudge() {
        var keys = NudgeKeys()
        #expect(keys.press(.us("a")) == .leave)
    }

    /// Alt is likely still down from a 100 pt step, and Alt+d types `∂`.
    @Test(arguments: [.us("d"), .us("d", .maskShift), .us("d", .maskAlternate),
                      .code(KeyCode.space), .code(KeyCode.returnKey), .code(KeyCode.keypadEnter)] as [KeyPress])
    func dragGrabsThenDrops(_ key: KeyPress) {
        var keys = DragKeys()
        #expect(!keys.isHolding)
        #expect(keys.press(key) == .perform(.grab))
        #expect(keys.isHolding)
        #expect(keys.press(.code(KeyCode.left)) == .perform(.move(CGVector(dx: -1, dy: 0))))
        #expect(keys.isHolding)
        #expect(keys.press(key) == .perform(.drop))
        #expect(!keys.isHolding)
    }

    /// The session releases the button when it closes, so the machine must
    /// still say that it is held.
    @Test func leavingDragWhileHoldingKeepsTheButtonMarkedAsHeld() {
        var keys = ModeKeys(DragKeys(), cancelKey: KeyCode.escape)
        _ = keys.keyDown(.us("d"))
        #expect(keys.keyDown(.us("x")) == .leave)
        #expect(keys.vocabulary.isHolding)
        #expect(keys.keyDown(.us("c", .maskControl)) == .leave)
        #expect(keys.keyDown(.code(KeyCode.escape)) == .quit)
        #expect(keys.vocabulary.isHolding)
    }
}
