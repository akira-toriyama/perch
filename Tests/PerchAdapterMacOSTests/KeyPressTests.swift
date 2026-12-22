import AppKit
import Testing
import PerchCore
@testable import PerchAdapterMacOS

/// Reads real key events under the current keyboard layout. The letters are
/// not named here, because the layout of the machine decides them.
@MainActor
struct KeyPressTests {

    /// The keys that type a letter or a digit on an ANSI keyboard (0x0A is
    /// the ISO section key).
    private static let textKeys = (CGKeyCode(0)...CGKeyCode(0x1D)).filter { $0 != 0x0A }

    private func press(_ code: CGKeyCode, _ flags: CGEventFlags = []) throws -> KeyPress {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
        event.flags = flags
        // An event that arrives at a tap carries the text of the key with its
        // modifiers. One made here keeps the text without them, so put it in.
        let text = Array(try #require(NSEvent(cgEvent: event)?.characters).utf16)
        event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text)
        return KeyPress(event)
    }

    @Test(arguments: [
        .maskShift, .maskAlternate, .maskControl, .maskCommand,
        [.maskAlternate, .maskShift], [.maskCommand, .maskShift],
    ] as [CGEventFlags])
    func bareIsWhatTheKeyTypesWithNoModifier(_ flags: CGEventFlags) throws {
        for code in Self.textKeys {
            let plain = try press(code)
            let held = try press(code, flags)
            #expect(plain.bare == plain.typed)
            #expect(held.bare == plain.typed, "key code \(code)")
            #expect(held.flags.isSuperset(of: flags))
            #expect(held.code == code)
        }
    }

    /// Otherwise the test above proves nothing.
    @Test(arguments: [.maskShift, .maskAlternate, .maskControl] as [CGEventFlags])
    func theModifierDoesChangeWhatTheKeyTypes(_ flags: CGEventFlags) throws {
        let changed = try Self.textKeys.filter { try press($0, flags).typed != press($0).typed }
        #expect(!changed.isEmpty)
    }

    /// A text expander posts events that carry their own text, on key code 0.
    @Test func anEventWithItsOwnTextKeepsIt() throws {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        event.flags = []
        event.keyboardSetUnicodeString(stringLength: 1, unicodeString: Array("Z".utf16))
        let key = KeyPress(event)
        #expect(key.typed == "z")
        #expect(key.bare == "z")
    }
}
