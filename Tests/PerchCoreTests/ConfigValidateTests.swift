import Foundation
import Testing
@testable import PerchCore

/// What a file with one mistake in it is told. `ConfigFixtureTests` holds the
/// rest of the messages; a file with no mistake gets none there.
struct ConfigValidateTests {

    @Test func theShippedTemplateIsValid() throws {
        let template = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Tests/PerchCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // <repo root>
            .appendingPathComponent("config.toml")
        let load = PerchConfig.file.load(text: try String(contentsOf: template, encoding: .utf8))
        #expect(load.messages == [])
        #expect(load.isValid)
    }

    /// Each mistake is one message, which opens with the path of the key.
    @Test(arguments: [
        // a table that perch does not have, with and without a key in it
        ("[overlya]\nfont-size = 20", "overlya "),
        ("[overlya]", "overlya "),
        ("[overlay.theme.mine]\naccent = \"red\"", "overlay.theme "),
        // a key that perch does not have, or no longer has
        ("[overlay]\nbogus-key = 1", "overlay.bogus-key "),
        ("[overlay.border]\ncolor-cycle-ms = 5000", "overlay.border.color-cycle-ms "),
        // inside the tables whose names the user picks
        ("[overlay.themes.mine]\npillbg = \"#1a1a1a\"", "overlay.themes.mine.pillbg "),
        ("[overlay.themes.mine]\npill-bg-alpha = \"high\"", "overlay.themes.mine.pill-bg-alpha "),
        ("[overlay.themes.mine]\nfont = \"comic\"", "overlay.themes.mine.font "),
        ("[behavior.\"com.microsoft.Word\"]\nmin-siez = 20",
         "behavior.com.microsoft.Word.min-siez "),
        ("[behavior.\"com.figma.Desktop\"]\nappear-effect = \"explode\"",
         "behavior.com.figma.Desktop.appear-effect "),
        ("[search.synonyms]\nclose = \"shut\"", "search.synonyms.close "),
        ("[search.synonyms]\nclose = [\"shut\", 3]", "search.synonyms.close"),
        // read as the name of an app, which has to be a table
        ("[behavior]\nmin-siez = 20", "behavior.min-siez "),
    ])
    func aMistakeIsOneMessage(_ source: String, _ opening: String) {
        let load = PerchConfig.file.load(text: source)
        #expect(!load.isValid)
        #expect(load.messages.count == 1, "\(load.messages)")
        #expect(load.messages.first?.hasPrefix(opening) == true, "\(load.messages)")
    }
}
