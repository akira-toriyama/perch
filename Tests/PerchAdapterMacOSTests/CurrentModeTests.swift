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

    /// The last mode is off the screen before it is read for the next one, and
    /// keeps the keyboard until the next one has it.
    @Test func anotherVerbTakesThePlaceOfTheModeThatIsUp() {
        use("menu")
        #expect(journal.lines == ["read", "open", "install"])
        use("windows")
        #expect(journal.lines == ["close", "hold", "read", "open", "install", "uninstall"])
    }

    @Test func theVerbOfTheModeThatIsUpEndsIt() {
        use("vision")
        #expect(use("vision") == nil)
        #expect(journal.lines == ["close", "uninstall"])
        #expect(use("vision") != nil)
    }

    /// After a label with Cmd+Shift, the mode waits for its own verb.
    @Test func theVerbOfAModeThatHasMadeWayEntersItAgain() throws {
        let (mode, _) = try #require(use("activate"))
        mode.makeWay()
        #expect(journal.lines.suffix(2) == ["close", "hold"])
        #expect(use("activate") != nil)
        #expect(journal.lines == ["read", "open", "install", "uninstall"])
    }

    /// The pills of hint mode are red for a moment after a miss.
    @Test func theVerbOfAModeThatPlaysItsEndEntersItAgain() throws {
        let (mode, _) = try #require(use("activate"))
        mode.playsItsEnd = true
        #expect(use("activate") != nil)
        #expect(journal.lines == ["close", "hold", "read", "open", "install", "uninstall"])
    }

    @Test func aModeThatEndedByItselfIsNoLongerUp() throws {
        let (_, tap) = try #require(use("grid"))
        let leave = KeyPress(code: 0xff, typed: "x", bare: "x")
        #expect(try #require(tap.handlers).press(leave))
        #expect(use("grid") != nil)
        #expect(journal.lines == ["read", "open", "install"])

        use("scroll", works: false)
        #expect(use("scroll") != nil)
    }

    @Test func nothingToEnterStillEndsTheModeThatIsUp() {
        use("grid")
        journal.lines = []
        #expect(!current.enter("regional") { _ in nil })
        #expect(journal.lines == ["close", "hold", "uninstall"])
        current.end()
        #expect(journal.lines == ["close", "hold", "uninstall"])
    }
}
