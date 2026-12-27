import Testing
@testable import PerchCore

struct MenuItemTextTests {

    @Test func thePathJoinsTheTitles() {
        #expect(MenuItemText.path(of: "File", below: "") == "File")
        #expect(MenuItemText.path(of: "Save As…", below: "File") == "File > Save As…")
    }

    @Test func aNodeWithoutATitleAddsNoSegment() {
        #expect(MenuItemText.path(of: "", below: "File") == "File")
        #expect(MenuItemText.path(of: "", below: "") == "")
    }

    /// Raw values, as AX reports them. Bit 3 takes ⌘ away; the absence of every
    /// bit is ⌘ alone.
    @Test(arguments: [
        (0, "⌘N"),
        (1, "⇧⌘N"),
        (2, "⌥⌘N"),
        (4, "⌃⌘N"),
        (3, "⌥⇧⌘N"),
        (7, "⌃⌥⇧⌘N"),
        (8, "N"),
        (9, "⇧N"),
        (12, "⌃N"),
        (15, "⌃⌥⇧N"),
    ])
    func theModifiersComeInTheOrderOfMacOS(_ raw: Int, _ expected: String) {
        #expect(MenuItemText.shortcut(char: "N", modifiers: .init(rawValue: raw)) == expected)
    }

    /// Enter Full Screen is 24 and Fill 28; the others are of a menu made for the
    /// purpose. macOS 26.5 writes them in this order.
    @Test(arguments: [
        (24, "🌐\u{FE0E}F"),
        (28, "⌃🌐\u{FE0E}F"),
        (16, "⌘🌐\u{FE0E}F"),
        (23, "⌃⌥⇧⌘🌐\u{FE0E}F"),
    ])
    func fnComesLast(_ raw: Int, _ expected: String) {
        #expect(MenuItemText.shortcut(char: "F", modifiers: .init(rawValue: raw)) == expected)
    }

    @Test func theKeyIsUppercase() {
        #expect(MenuItemText.shortcut(char: "s", modifiers: []) == "⌘S")
        #expect(MenuItemText.shortcut(char: ",", modifiers: []) == "⌘,")
    }
}
