import Testing
@testable import PerchCore

/// `HotkeyCombo.description` is the one spelling the log, the status file
/// and `config --doctor` print, and `parse` reads it back.
@Suite struct HotkeyComboTests {
    @Test func spellsModifiersInCtrlAltShiftCmdOrder() {
        #expect(HotkeyCombo.parse("cmd+shift+alt+ctrl+j")?.description == "ctrl+alt+shift+cmd+j")
        #expect(HotkeyCombo.parse("Shift+Space")?.description == "shift+space")
        #expect(HotkeyCombo.parse("f1")?.description == "f1")
    }

    @Test(arguments: ["shift+space", "ctrl+alt+j", "cmd+f1", "ctrl+alt+shift+cmd+k", "esc"])
    func parseReadsItsOwnSpellingBack(_ spelled: String) throws {
        let combo = try #require(HotkeyCombo.parse(spelled))
        #expect(HotkeyCombo.parse(combo.description) == combo)
        #expect(combo.description == spelled)
    }
}
