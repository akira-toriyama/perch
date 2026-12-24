import CoreGraphics
import PerchCore

extension KeyPress {
    /// The key that types `ch` on a US keyboard, pressed with `flags`. `typed`
    /// is what macOS gives for that combination, read from real events
    /// (`KeyPressTests` in PerchAdapterMacOSTests checks the translation).
    static func us(_ ch: Character, _ flags: CGEventFlags = [], at time: Double = 0) -> KeyPress {
        let typed: String = if flags.contains(.maskControl), let ascii = ch.asciiValue, ch.isLetter {
            String(UnicodeScalar(ascii & 0x1f))
        } else if flags.contains(.maskAlternate) {
            option[ch, default: "≈"]
        } else if flags.contains(.maskShift) {
            shift[ch, default: String(ch)]
        } else {
            String(ch)
        }
        // No test here depends on the key code of a character key.
        return KeyPress(code: 0xff, flags: flags, typed: typed, bare: String(ch), time: time)
    }

    /// A key that types no text, matched by its code.
    static func code(_ code: CGKeyCode, _ flags: CGEventFlags = []) -> KeyPress {
        KeyPress(code: code, flags: flags, typed: "\u{F700}", bare: "\u{F700}")
    }

    /// What it posts again while it is held down.
    var again: KeyPress {
        KeyPress(code: code, flags: flags, typed: typed, bare: bare, time: time, isRepeat: true)
    }

    private static let option: [Character: String] = [
        "a": "å", "s": "ß", "d": "∂", "j": "∆", "c": "ç", "1": "¡", "5": "∞", "9": "ª",
        // Option+e waits for the letter to put an accent on.
        "e": "",
    ]
    private static let shift: [Character: String] = [
        "1": "!", "2": "@", "5": "%", "9": "(", ",": "<",
    ]
}

extension KeyVocabulary {
    /// Press keys that must not end the mode or reach the app, and return the
    /// last reply.
    @discardableResult
    mutating func type(_ keys: String) -> KeyReply<Action> {
        var last = KeyReply<Action>.swallow
        for ch in keys { last = press(.us(ch)) }
        return last
    }
}
