import CoreGraphics
import Foundation
import Synchronization
import Testing
import PerchCore
@testable import PerchAdapterMacOS

/// What the tap does with the keys, on the thread that it runs on. No tap is
/// installed here, and no event is posted.
@MainActor
@Suite(.serialized)
struct KeyTapTests {

    /// The time that the tap reads.
    private final class Clock: Sendable {
        private let time = Mutex<TimeInterval>(0)
        var now: TimeInterval {
            get { time.withLock { $0 } }
            set { time.withLock { $0 = newValue } }
        }
    }

    private final class Sent {
        var events: [CGEvent] = []
    }

    private let journal = Journal()
    private let clock = Clock()
    private let sent = Sent()

    /// The tap of a mode that ends at key 7 and gives it to the app.
    private func make() -> KeyTap {
        let tap = KeyTap(clock: { [clock] in clock.now }, send: { [journal, sent] event in
            let up = event.type == .keyUp ? " up" : ""
            journal.lines.append("send \(event.getIntegerValueField(.keyboardEventKeycode))\(up)")
            sent.events.append(event)
        })
        tap.handlers = KeyHandlers(
            keyDown: { [journal, weak tap] key in
                journal.lines.append("answer \(key.code)")
                return key.code == 7 ? (true, { tap?.uninstall() }) : (false, {})
            },
            gaveUp: { [journal, weak tap] in
                journal.lines.append("gave up")
                tap?.uninstall()
            })
        return tap
    }

    private func key(_ code: CGKeyCode, up: Bool = false) throws -> CGEvent {
        try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: !up))
    }

    /// What a key posts while it is held down.
    private func again(_ code: CGKeyCode) throws -> CGEvent {
        let event = try key(code)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        return event
    }

    /// Whether each event reaches the app. The main thread is blocked until
    /// the tap has said so for all of them.
    private func type(_ events: CGEvent..., into tap: KeyTap) throws -> [Bool] {
        try type(events, into: tap)
    }

    private func type(_ events: [CGEvent], into tap: KeyTap) throws -> [Bool] {
        nonisolated(unsafe) let events = events
        nonisolated(unsafe) var reached: [Bool] = []
        let done = DispatchSemaphore(value: 0)
        KeyTapThread.perform {
            reached = events.map { tap.reachesApp($0.type, $0) }
            done.signal()
        }
        try #require(done.wait(timeout: .now() + 10) == .success, "the tap waits for the main thread")
        return reached
    }

    /// Let the mode answer every key that the tap holds.
    private func answers() async {
        await withCheckedContinuation { done in
            KeyTapThread.perform { DispatchQueue.main.async { done.resume() } }
        }
    }

    @Test func aBusyMainThreadLeaksNoKeyAndAnswersInOrder() async throws {
        let tap = make()
        #expect(try type(key(2), key(7), key(2), into: tap) == [false, false, false])
        #expect(journal.lines.isEmpty)
        await answers()
        // The mode has ended at 7, so the last key is the app's.
        #expect(journal.lines == ["answer 2", "answer 7", "send 7", "send 2"])
        #expect(try type(sent.events, into: tap) == [true, true])
        #expect(try type(key(2), into: tap) == [true])
    }

    /// The main thread is free here. A click that the answer posts before the
    /// callback has returned does not reach the app.
    @Test func theAnswerWaitsUntilTheCallbackHasReturned() async throws {
        let tap = make()
        nonisolated(unsafe) let event = try key(2)
        let inCallback = Mutex(false)
        tap.handlers?.keyDown = { [journal] _ in
            journal.lines.append("in callback: \(inCallback.withLock { $0 })")
            return (false, {})
        }
        await withCheckedContinuation { done in
            KeyTapThread.perform {
                inCallback.withLock { $0 = true }
                _ = tap.reachesApp(.keyDown, event)
                Thread.sleep(forTimeInterval: 0.05)
                inCallback.withLock { $0 = false }
                done.resume()
            }
        }
        await answers()
        #expect(journal.lines == ["in callback: false"])
    }

    /// Cmd+Shift: from the label on, the keys are for the mode that comes next.
    @Test func whatIsTypedBetweenTwoModesReachesNeitherTheAppNorTheLastMode() async throws {
        let tap = make()
        tap.hold()
        #expect(try type(key(2), key(2, up: true), key(3), into: tap) == [false, false, false])
        await answers()
        #expect(journal.lines.isEmpty)

        // No mode came, so the app gets them after all.
        tap.uninstall()
        await answers()
        await answers()
        #expect(journal.lines == ["send 2", "send 2 up", "send 3"])
    }

    /// The next mode answers them before what was typed since it came up.
    @Test func theNextModeAnswersWhatWasTypedBeforeIt() async throws {
        let last = make(), next = make()
        KeyTap.current = next
        defer { KeyTap.current = nil }
        last.hold()
        #expect(try type(key(2), key(2, up: true), key(3), into: last) == [false, false, false])
        #expect(try type(key(4), into: next) == [false])
        last.uninstall()
        await answers()
        await answers()
        #expect(journal.lines == ["answer 2", "send 2 up", "answer 3", "answer 4"])
        // The app never had the press of 3, and gets its release at once.
        #expect(try type(key(3, up: true), into: next) == [true])
        #expect(try type(key(3, up: true), into: last) == [true])
        #expect(last.isDone)
    }

    /// Cmd+Shift with a label, held for long enough to repeat: before the last
    /// mode has answered it, between the modes, and when the next one is up.
    @Test func theNextModeDoesNotTakeAHeldKeyForNewOnes() async throws {
        let last = make(), next = make()
        KeyTap.current = next
        defer { KeyTap.current = nil }
        last.handlers?.keyDown = { [journal, weak last] key in
            journal.lines.append("label \(key.code)")
            return (false, { last?.hold() })
        }
        #expect(try type(key(2), again(2), into: last) == [false, false])
        await answers()
        #expect(try type(again(2), key(3), again(3), into: last) == [false, false, false])
        last.uninstall()
        #expect(try type(again(2), again(3), into: next) == [false, false])
        await answers()
        await answers()
        #expect(journal.lines == ["label 2", "answer 3", "answer 3", "answer 3"])
    }

    /// The key that ended the mode is still down. The app never had its press.
    @Test func theAppDoesNotGetTheRepeatsOfAKeyThatEndedTheMode() async throws {
        let tap = make()
        tap.handlers?.keyDown = { [weak tap] _ in (false, { tap?.uninstall() }) }
        #expect(try type(key(2), again(2), into: tap) == [false, false])
        await answers()
        #expect(try type(again(2), into: tap) == [false])
        #expect(!tap.isDone)
        #expect(try type(key(2, up: true), into: tap) == [true])
        #expect(tap.isDone)
        #expect(journal.lines.isEmpty)
        // macOS keeps the release from a tap while a password is typed.
        tap.handlers = make().handlers
        #expect(try type(key(2), into: tap) == [false])
        await answers()
        tap.handlers = nil
        #expect(try type(key(2), again(2), into: tap) == [true, true])
    }

    @Test func theAppGetsTheRepeatsOfAKeyThatItGot() async throws {
        let tap = make()
        #expect(try type(key(7), again(7), into: tap) == [false, false])
        await answers()
        #expect(journal.lines == ["answer 7", "send 7", "send 7"])
        #expect(try type(sent.events, into: tap) == [true, true])
        #expect(try type(again(7), into: tap) == [true])
    }

    /// The tap is still there when the app gets a key from it.
    @Test func aKeyThatTheTapHasSentPassesItButNotTheTapOfTheNextMode() async throws {
        let tap = make()
        tap.handlers?.keyDown = { _ in (true, {}) }
        #expect(try type(key(3), into: tap) == [false])
        await answers()
        let back = try #require(sent.events.first)
        #expect(try type(back, into: tap) == [true])
        #expect(try type(back, into: make()) == [false])
    }

    /// chord knows the keys that it has posted by their `eventSourceUserData`,
    /// and would answer one without it as a key that the user typed.
    @Test(arguments: [0, 0x43_48_4F_52_44_00] as [Int64])
    func aSentKeyKeepsTheMarkOfTheAppThatPostedIt(_ mark: Int64) async throws {
        let tap = make()
        let typed = try [key(7), key(7, up: true)]
        // To write 0 would use up the one time that the field takes a value.
        for event in typed where mark != 0 {
            event.setIntegerValueField(.eventSourceUserData, value: mark)
        }
        #expect(try type(typed, into: tap) == [false, false])
        await answers()
        #expect(sent.events.map { $0.getIntegerValueField(.eventSourceUserData) } == [mark, mark])
        #expect(try type(sent.events, into: tap) == [true, true])
    }

    @Test func aReleaseIsHeldOnlyBehindItsPress() async throws {
        let tap = make()
        #expect(try type(key(2, up: true), into: tap) == [true])
        #expect(try type(key(7), key(3, up: true), key(7, up: true), into: tap) == [false, true, false])
        await answers()
        #expect(journal.lines == ["answer 7", "send 7", "send 7 up"])
    }

    /// What is typed while a key is on its way back through the tap would
    /// reach the app before it.
    @Test func theAppGetsASentKeyBeforeWhatWasTypedAfterIt() async throws {
        let tap = make()
        #expect(try type(key(7), into: tap) == [false])
        await answers()
        #expect(try type(key(7, up: true), key(3), into: tap) == [false, false])
        await answers()
        #expect(journal.lines == ["answer 7", "send 7", "send 7 up", "send 3"])
        #expect(try type(sent.events, into: tap) == [true, true, true])
        #expect(try type(key(4), into: tap) == [true])
    }

    @Test func theLastActionOfAModeDoesNotHoldBackWhatIsTypedMeanwhile() async throws {
        let tap = make()
        let next = try key(3)
        var reached: [Bool] = []
        tap.handlers?.keyDown = { [weak tap] _ in
            (false, {
                tap?.uninstall()
                reached = (try? self.type(next, into: tap!)) ?? []
            })
        }
        #expect(try type(key(2), into: tap) == [false])
        await answers()
        #expect(reached == [true])
    }

    /// The peek key: the mode decides whether the app gets its release.
    @Test(arguments: [true, false])
    func theModeAnswersTheReleaseOfItsOwnKey(_ reaches: Bool) async throws {
        let tap = make()
        tap.handlers?.release = (49, { [journal] in
            journal.lines.append("release")
            return reaches
        })
        #expect(try type(key(49), into: tap) == [false])
        await answers()
        #expect(try type(key(49, up: true), into: tap) == [false])
        await answers()
        #expect(journal.lines == ["answer 49", "release"] + (reaches ? ["send 49 up"] : []))
    }

    /// A hotkey that leaves the mode fires again only when both its press and
    /// its release are posted.
    @Test func theReleaseOfASentKeyIsSentToo() async throws {
        let tap = make()
        #expect(try type(key(7), into: tap) == [false])
        await answers()
        #expect(try type(sent.events, into: tap) == [true])
        #expect(!tap.isDone)
        #expect(try type(key(7, up: true), into: tap) == [false])
        await answers()
        #expect(tap.isDone)
        #expect(journal.lines == ["answer 7", "send 7", "send 7 up"])
        #expect(try type([sent.events[1], key(7), key(7, up: true)], into: tap) == [true, true, true])
    }

    /// The hotkey that entered the mode can have the peek key in it, and it
    /// can be held for long enough to repeat. Nothing of it is the mode's.
    @Test func theModeHearsNothingOfTheHotkeyThatEnteredIt() async throws {
        let tap = make()
        tap.handlers?.release = (49, { [journal] in
            journal.lines.append("release")
            return false
        })
        #expect(try type(again(49), key(49, up: true), into: tap) == [false, true])
        await answers()
        #expect(journal.lines.isEmpty)
    }

    @Test func modifiersReachTheAppAtOnce() async throws {
        let tap = make()
        tap.handlers?.modifiers = { [journal] in journal.lines.append("modifiers \($0.rawValue)") }
        let shift = try key(56)
        shift.type = .flagsChanged
        shift.flags = .maskShift
        #expect(try type(key(2), shift, into: tap) == [false, true])
        await answers()
        #expect(journal.lines == ["answer 2", "modifiers \(CGEventFlags.maskShift.rawValue)"])
    }

    /// A main thread that never comes back must not take the keyboard along.
    @Test func theTapLetsGoOfTheKeyboardAndTheModeEnds() async throws {
        let tap = make()
        #expect(try type(key(2), key(7), into: tap) == [false, false])
        clock.now = KeyTap.patience
        #expect(try type(key(2), into: tap) == [false])
        clock.now = KeyTap.patience + 0.1
        #expect(try type(key(2), key(2, up: true), key(3), into: tap) == [true, true, true])
        await answers()
        #expect(journal.lines == ["gave up"])
        #expect(tap.handlers == nil)
    }

    @Test func aKeyThatIsAnsweredTooLateEndsTheModeInstead() async throws {
        let tap = make()
        #expect(try type(key(2), key(7), into: tap) == [false, false])
        clock.now = KeyTap.patience + 0.1
        await answers()
        #expect(journal.lines == ["gave up"])
        #expect(try type(key(2), into: tap) == [true])
    }

    /// The answer to a key can be what keeps the main thread busy.
    @Test func aKeyIsNotSentWhenItsOwnAnswerTookTooLong() async throws {
        let tap = make()
        let last = try key(3)
        var reached: [Bool] = []
        tap.handlers?.keyDown = { [clock] _ in
            (true, {
                clock.now = KeyTap.patience + 0.1
                reached = (try? self.type(last, into: tap)) ?? []
            })
        }
        #expect(try type(key(2), into: tap) == [false])
        await answers()
        #expect(reached == [true])
        #expect(journal.lines == ["gave up"])
    }
}
