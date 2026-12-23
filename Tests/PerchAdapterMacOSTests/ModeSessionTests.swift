import CoreGraphics
import Testing
import PerchCore
@testable import PerchAdapterMacOS

/// The life of a mode, on a stand-in for the event tap.
@MainActor
struct ModeSessionTests {

    private let journal = Journal()

    private func make(
        works: Bool = true, cancelKey: String = "esc", peekKey: String = "", badge: Bool = false
    ) -> (FakeMode, FakeTap) {
        let tap = FakeTap(journal, works: works)
        let mode = FakeMode(
            journal, tap, cancelKey: cancelKey, peekKey: peekKey, badge: badge,
            onEnd: { [journal] _ in journal.lines.append("onEnd") })
        return (mode, tap)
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

    @Test func aTapThatGivesUpEndsTheMode() throws {
        let (mode, tap) = make()
        mode.start()
        try #require(tap.handlers).gaveUp()
        #expect(journal.lines == ["open", "install", "close", "uninstall", "onEnd"])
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
        #expect(plainTap.handlers?.release == nil)
        #expect(plainTap.handlers?.modifiers == nil)

        journal.lines = []
        let (mode, tap) = make(peekKey: "space", badge: true)
        mode.start()
        let handlers = try #require(tap.handlers)
        #expect(handlers.keyDown(key(" ", code: KeyCode.space)) == false)
        let release = try #require(handlers.release)
        #expect(release.key == KeyCode.space)
        #expect(release.reachesApp() == false)
        #expect(release.reachesApp() == true)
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
