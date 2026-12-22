import CoreGraphics
import Testing
@testable import PerchCore

/// The front stage that every mode shares: cancel, peek, Ctrl, in that order.
struct ModeKeysTests {

    /// Records what gets through to the vocabulary.
    private struct Probe: KeyVocabulary {
        var allowsPeek = true
        var seen: [KeyPress] = []
        mutating func press(_ key: KeyPress) -> KeyReply<String> {
            seen.append(key)
            return .perform(key.bare)
        }
    }

    private static let esc = KeyCode.escape
    private static let space = KeyCode.space

    private func keys(peek: CGKeyCode? = space) -> ModeKeys<Probe> {
        ModeKeys(Probe(), cancelKey: Self.esc, peekKey: peek)
    }

    @Test(arguments: [[], .maskShift, .maskControl, .maskAlternate, .maskCommand] as [CGEventFlags])
    func theCancelKeyQuitsWithAnyModifier(_ flags: CGEventFlags) {
        var keys = keys()
        #expect(keys.keyDown(.code(Self.esc, flags)) == .quit)
        #expect(keys.vocabulary.seen.isEmpty)
    }

    @Test func theCancelKeyComesBeforeThePeekKey() {
        var keys = ModeKeys(Probe(), cancelKey: Self.space, peekKey: Self.space)
        #expect(keys.keyDown(.code(Self.space)) == .quit)
    }

    @Test func holdingThePeekKeyHidesOnceAndReleasingItShows() {
        var keys = keys()
        #expect(keys.keyDown(.code(Self.space)) == .peek(true))
        #expect(keys.keyDown(.code(Self.space)) == .swallow)
        #expect(keys.keyUp(0) == .pass)
        #expect(keys.keyUp(Self.space) == .peek(false))
        #expect(keys.keyUp(Self.space) == .pass)
        #expect(keys.vocabulary.seen.isEmpty)
    }

    /// Cmd+Space and the like are not a peek. Ctrl+Space is.
    @Test func thePeekKeyPeeksWithNoModifierButCtrl() {
        for flags in [.maskShift, .maskAlternate, .maskCommand] as [CGEventFlags] {
            var keys = keys()
            #expect(keys.keyDown(.code(Self.space, flags)) == .perform("\u{F700}"))
        }
        var keys = keys()
        #expect(keys.keyDown(.code(Self.space, .maskControl)) == .peek(true))
    }

    @Test func thePeekKeyIsAnOrdinaryKeyWhenPeekIsOff() {
        var off = keys(peek: nil)
        #expect(off.keyDown(.code(Self.space)) == .perform("\u{F700}"))
        var refused = keys()
        refused.vocabulary.allowsPeek = false
        #expect(refused.keyDown(.code(Self.space)) == .perform("\u{F700}"))
    }

    @Test func ctrlLeavesAndReachesTheApp() {
        var keys = keys()
        let reply = keys.keyDown(.us("c", .maskControl))
        #expect(reply == .leave)
        #expect(reply.reachesApp)
        #expect(keys.vocabulary.seen.isEmpty)
    }

    @Test func onlyThreeRepliesReachTheApp() {
        typealias Reply = KeyReply<String>
        for reply in [Reply.pass, .performAndPass(""), .leave] { #expect(reply.reachesApp) }
        for reply in [Reply.swallow, .perform(""), .quit, .peek(true), .peek(false)] {
            #expect(!reply.reachesApp)
        }
    }
}
