import CoreGraphics
import Foundation
import Testing
import PerchCore
@testable import PerchAdapterMacOS

/// What the tap does with a keyDown. No tap is installed here, and no event is
/// posted.
@MainActor
struct KeyTapTests {

    private let journal = Journal()

    private func make(answersLater: Bool) -> KeyTap {
        let tap = KeyTap(answersLater: answersLater, send: { [journal] event in
            journal.lines.append("send \(event.getIntegerValueField(.keyboardEventKeycode))")
        })
        tap.handlers = KeyHandlers(keyDown: { [journal, weak tap] key in
            journal.lines.append("answer \(key.code)")
            guard key.code == 7 else { return false }
            tap?.uninstall()
            return true
        })
        return tap
    }

    private func keyDown(_ code: CGKeyCode) throws -> CGEvent {
        try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
    }

    /// Run what the main queue holds now.
    private func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @Test func aKeyIsAnsweredInTheCallback() throws {
        let tap = make(answersLater: false)
        #expect(tap.reachesApp(.keyDown, try keyDown(2)) == false)
        #expect(tap.reachesApp(.keyDown, try keyDown(7)) == true)
        #expect(journal.lines == ["answer 2", "answer 7"])
    }

    /// Drag mode releases the button while it answers, so the callback must
    /// have returned by then, and the app gets the key only after that.
    @Test func aLaterAnswerRunsAfterTheCallbackAndThenSendsTheKey() async throws {
        let tap = make(answersLater: true)
        for code: CGKeyCode in [2, 7, 2] {
            #expect(tap.reachesApp(.keyDown, try keyDown(code)) == false)
        }
        #expect(journal.lines.isEmpty)
        await nextTurn()
        // The mode has ended at 7, so the last key is the app's.
        #expect(journal.lines == ["answer 2", "answer 7", "send 7", "send 2"])
    }
}
