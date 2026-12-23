import CoreGraphics

/// The badge that every pill shows while a modifier is held: what a label
/// does when it is typed now. Each mode gives its own verb, since the same
/// modifier does something else in hint mode and in the grid.
extension ModifierBadgeStyle {
    /// Nil when there is nothing to show.
    public func text(for flags: CGEventFlags, verb: (CGEventFlags) -> String) -> String? {
        // The order in which macOS writes a shortcut. Ctrl has no verb, but
        // the badge names what is held.
        let glyphs = [(CGEventFlags.maskControl, "⌃"), (.maskAlternate, "⌥"),
                      (.maskShift, "⇧"), (.maskCommand, "⌘")]
            .filter { flags.contains($0.0) }.map(\.1).joined()
        guard self != .off, !glyphs.isEmpty else { return nil }
        let verb = self == .action ? verb(flags) : ""
        return verb.isEmpty ? glyphs : "\(glyphs) \(verb)"
    }
}

extension HintAction {
    /// Empty for the plain press and for the actions that no modifier selects.
    public var badgeVerb: String {
        switch self {
        case .pressContinuous: "Chain"
        case .copyTitle:       "Copy"
        case .focus:           "Focus"
        case .rightClick:      "Right"
        default:               ""
        }
    }
}

extension GridClick {
    /// Empty for the plain click.
    public var badgeVerb: String {
        switch self {
        case .leftClick:           ""
        case .rightClick:          "Right"
        case .warpOnly:            "Move"
        case .leftClickContinuous: "Chain"
        }
    }
}
