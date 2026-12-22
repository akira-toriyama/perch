import PerchCore
import Testing
@testable import PerchAdapterMacOS

/// Entering, switching and ending a mode, by its verb. Every mode here has
/// the same class, as `--menu` and `--windows` have.
@MainActor
struct CurrentModeTests {

    private let journal = Journal()
    private let current = CurrentMode<String>()

    /// Use `verb`, and return the mode and its tap when it was built.
    @discardableResult
    private func use(_ verb: String, works: Bool = true) -> (mode: FakeMode, tap: FakeTap)? {
        var made: (FakeMode, FakeTap)?
        journal.lines = []
        let started = current.enter(verb) { onEnd in
            journal.lines.append("read")
            let tap = FakeTap(journal, works: works)
            let mode = FakeMode(journal, tap, onEnd: onEnd)
            made = (mode, tap)
            return mode
        }
        #expect(started == (made != nil && works))
        return made
    }

    /// The last mode is gone before the screen is read for the next one.
    @Test func anotherVerbTakesThePlaceOfTheModeThatIsUp() {
        use("menu")
        #expect(journal.lines == ["read", "open", "install"])
        use("windows")
        #expect(journal.lines == ["close", "uninstall", "read", "open", "install"])
    }

    @Test func theVerbOfTheModeThatIsUpEndsIt() {
        use("vision")
        #expect(use("vision") == nil)
        #expect(journal.lines == ["close", "uninstall"])
        #expect(use("vision") != nil)
    }

    /// Cmd+Shift enters the mode again while its match effect still plays.
    @Test func theVerbOfAResolvedModeEntersItAgain() throws {
        let (mode, _) = try #require(use("activate"))
        mode.isResolved = true
        #expect(use("activate") != nil)
        #expect(journal.lines == ["close", "uninstall", "read", "open", "install"])
    }

    /// A Cmd+Shift click in the grid ends the grid first, then enters it.
    @Test func aModeThatEndedByItselfIsNoLongerUp() throws {
        let (_, tap) = try #require(use("grid"))
        let leave = KeyPress(code: 0xff, typed: "x", bare: "x")
        #expect(try #require(tap.handlers).keyDown(leave))
        #expect(use("grid") != nil)
        #expect(journal.lines == ["read", "open", "install"])

        use("scroll", works: false)
        #expect(use("scroll") != nil)
    }

    @Test func nothingToEnterStillEndsTheModeThatIsUp() {
        use("grid")
        journal.lines = []
        #expect(!current.enter("regional") { _ in nil })
        #expect(journal.lines == ["close", "uninstall"])
        current.end()
        #expect(journal.lines == ["close", "uninstall"])
    }
}
