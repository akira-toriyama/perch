import CoreGraphics
import Testing
import PerchCore
@testable import PerchAdapterMacOS

/// The life of a mode, on a stand-in for the event tap.
@MainActor
struct ModeSessionTests {

    /// Everything that happened, in order. The tests run it on the main
    /// actor only.
    private final class Journal: @unchecked Sendable {
        var lines: [String] = []
    }

    private final class FakeTap: KeyEventSource, @unchecked Sendable {
        let journal: Journal
        let works: Bool
        var handlers: KeyHandlers?
        init(_ journal: Journal, works: Bool) {
            self.journal = journal
            self.works = works
        }
        func install(_ handlers: KeyHandlers) -> Bool {
            journal.lines.append("install")
            self.handlers = handlers
            return works
        }
        func uninstall() {
            journal.lines.append("uninstall")
        }
    }

    private struct Letters: KeyVocabulary {
        mutating func press(_ key: KeyPress) -> KeyReply<String> {
            key.bare == "x" ? .leave : .perform(key.bare)
        }
    }

    private final class Mode: ModeSession {
        let name = "test"
        let tap: ModeKeyTap<Letters>
        let onEnd: (any ModeSession) -> Void
        let journal: Journal
        init(_ journal: Journal, _ source: FakeTap, cancelKey: String, peekKey: String, badge: Bool) {
            self.journal = journal
            self.tap = ModeKeyTap(
                Letters(), cancelKey: cancelKey, peekKey: peekKey,
                onModifiers: badge ? { _ in journal.lines.append("modifiers") } : nil,
                source: source)
            self.onEnd = { _ in journal.lines.append("onEnd") }
        }
        func open() { journal.lines.append("open") }
        func close() { journal.lines.append("close") }
        func peek(_ hidden: Bool) { journal.lines.append("peek \(hidden)") }
        func perform(_ action: String) { journal.lines.append("perform \(action)") }
    }

    private let journal = Journal()

    private func make(
        works: Bool = true, cancelKey: String = "esc", peekKey: String = "", badge: Bool = false
    ) -> (Mode, FakeTap) {
        let tap = FakeTap(journal, works: works)
        return (Mode(journal, tap, cancelKey: cancelKey, peekKey: peekKey, badge: badge), tap)
    }

    private func key(_ ch: String, code: CGKeyCode = 0xff) -> KeyPress {
        KeyPress(code: code, typed: ch, bare: ch)
    }

    /// Drag mode releases the mouse button in `close()`: a key that reached
    /// the app before that would act on a drag in progress.
    @Test func stopClosesWhileTheTapStillHoldsTheKeys() {
        let (mode, _) = make()
        #expect(mode.start())
        mode.stop()
        mode.stop()
        #expect(journal.lines == ["open", "install", "close", "uninstall"])
    }

    @Test func aKeyThatEndsTheModeClosesInTheSameOrderAndTellsTheOwner() throws {
        for (last, reaches) in [(key("x"), true), (key("", code: KeyCode.escape), false)] {
            journal.lines = []
            let (mode, tap) = make()
            mode.start()
            let handlers = try #require(tap.handlers)
            #expect(handlers.keyDown(key("a")) == false)
            #expect(handlers.keyDown(last) == reaches)
            mode.end()
            #expect(journal.lines == ["open", "install", "perform a", "close", "uninstall", "onEnd"])
        }
    }

    @Test func aTapThatCannotBeInstalledEndsTheMode() {
        let (mode, _) = make(works: false)
        #expect(!mode.start())
        #expect(journal.lines == ["open", "install", "close", "onEnd"])
        mode.stop()
        #expect(journal.lines.last == "onEnd")
    }

    @Test func theTapListensOnlyForWhatTheModeUses() throws {
        let (plain, plainTap) = make()
        plain.start()
        #expect(plainTap.handlers?.keyUp == nil)
        #expect(plainTap.handlers?.modifiers == nil)

        journal.lines = []
        let (mode, tap) = make(peekKey: "space", badge: true)
        mode.start()
        let handlers = try #require(tap.handlers)
        #expect(handlers.keyDown(key(" ", code: KeyCode.space)) == false)
        #expect(handlers.keyUp?(KeyCode.space) == false)
        #expect(handlers.keyUp?(KeyCode.space) == true)
        handlers.modifiers?(.maskShift)
        #expect(journal.lines == ["open", "install", "peek true", "peek false", "modifiers"])
    }

    @Test func anUnknownKeyNameFallsBack() {
        typealias Tap = ModeKeyTap<Letters>
        #expect(Tap.resolveCancelKeyCode("q") == 12)
        #expect(Tap.resolveCancelKeyCode("nonsense") == KeyCode.escape)
        #expect(Tap.resolvePeekKeyCode(" space ") == KeyCode.space)
        #expect(Tap.resolvePeekKeyCode("") == nil)
        #expect(Tap.resolvePeekKeyCode("nonsense") == nil)
    }
}
