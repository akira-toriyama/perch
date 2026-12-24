import CoreGraphics
import PerchCore
import Testing

/// The badge says what a label does while the modifiers are held, and that
/// depends on the mode.
struct ModifierBadgeTests {
    private static let held: [CGEventFlags] = [
        [], .maskShift, .maskAlternate, .maskCommand, [.maskCommand, .maskShift], .maskControl,
    ]

    private func badges(
        _ style: ModifierBadgeStyle, _ verb: (CGEventFlags) -> String
    ) -> [String?] {
        Self.held.map { style.text(for: $0, verb: verb) }
    }

    @Test func hintModeNamesTheActionOfTheLabel() {
        #expect(badges(.action) { HintAction(flags: $0).badgeVerb }
            == [nil, "⇧ Right", "⌥ Focus", "⌘ Copy", "⇧⌘ Chain", "⌃"])
    }

    /// Cmd copies nothing in the grid, and Option does nothing there.
    @Test func theGridNamesTheClickOfTheCell() {
        #expect(badges(.action) { GridClick(flags: $0).badgeVerb }
            == [nil, "⇧ Right", "⌥", "⌘ Move", "⇧⌘ Chain", "⌃"])
    }

    @Test func theGlyphStyleHasNoVerb() {
        #expect(badges(.glyph) { _ in "verb" } == [nil, "⇧", "⌥", "⌘", "⇧⌘", "⌃"])
        #expect(badges(.off) { _ in "verb" } == Self.held.map { _ in nil })
    }
}
