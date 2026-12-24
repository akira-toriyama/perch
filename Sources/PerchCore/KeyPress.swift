import CoreGraphics
import Foundation

/// One key press as the modes read it. The adapter's `KeyTap` fills it from
/// the event; everything a mode decides from it is pure logic in Core.
public struct KeyPress: Sendable, Equatable {
    public let code: CGKeyCode
    public let flags: CGEventFlags
    /// What the key types under the current keyboard layout with the held
    /// modifiers, lowercased. This is text: a search query takes it.
    public let typed: String
    /// What the same key types with no modifier held, lowercased. A key that
    /// stands for a command or a label is matched by this, because a
    /// modifier changes `typed`: on a US layout Option turns `a` into `å`,
    /// Shift turns `1` into `!`, and Ctrl turns `d` into a control character.
    public let bare: String
    /// Seconds on a monotonic clock.
    public let time: TimeInterval
    /// Posted because the key is still down, and not pressed again.
    public let isRepeat: Bool

    public init(
        code: CGKeyCode, flags: CGEventFlags = [],
        typed: String, bare: String, time: TimeInterval = 0, isRepeat: Bool = false
    ) {
        self.code = code
        self.flags = flags
        self.typed = typed
        self.bare = bare
        self.time = time
        self.isRepeat = isRepeat
    }

    func holds(_ modifiers: CGEventFlags) -> Bool {
        flags.isSuperset(of: modifiers)
    }
}

/// The virtual key codes that a mode matches by position, the same on every
/// layout (`kVK_*` in Carbon, which Core does not import).
public enum KeyCode {
    public static let returnKey: CGKeyCode = 36
    public static let space: CGKeyCode = 49
    public static let backspace: CGKeyCode = 51
    public static let escape: CGKeyCode = 53
    public static let keypadEnter: CGKeyCode = 76
    public static let left: CGKeyCode = 123
    public static let right: CGKeyCode = 124
    public static let down: CGKeyCode = 125
    public static let up: CGKeyCode = 126

    static func isReturn(_ code: CGKeyCode) -> Bool {
        code == returnKey || code == keypadEnter
    }
}
