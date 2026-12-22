import Testing
@testable import PerchCore

/// What the picker relies on in the hand-edited table: a glyph is its row's
/// id (`emoji:<glyph>`), and the keywords are the only text a query matches.
@Suite struct EmojiTableTests {

    @Test func glyphsAreUnique() {
        let rows = Dictionary(grouping: EmojiTable.entries, by: \.glyph)
        #expect(rows.filter { $0.value.count > 1 }.keys.sorted() == [])
        #expect(rows[""] == nil)
    }

    @Test func keywordsAreNonEmptyAndLowercase() {
        for entry in EmojiTable.entries {
            #expect(entry.keywords.contains { !$0.isWhitespace }, "\(entry.glyph)")
            #expect(entry.keywords == entry.keywords.lowercased(), "\(entry.glyph)")
        }
    }
}
