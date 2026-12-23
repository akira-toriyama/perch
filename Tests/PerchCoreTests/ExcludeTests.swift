import Testing
@testable import PerchCore

/// `[exclude].apps`. What a glob matches is tested in sill (`GlobTests`).
struct ExcludeTests {

    private func behavior(_ apps: String) -> BehaviorConfig {
        PerchConfig.parse("[exclude]\napps = \(apps)\n").behavior
    }

    @Test func aGlobMatches() {
        let behavior = behavior(#"["com.apple.calc*", "com.example.?"]"#)
        #expect(behavior.excludes("com.apple.calculator"))
        #expect(behavior.excludes("com.example.a"))
        #expect(!behavior.excludes("com.apple.Safari"))
        #expect(!behavior.excludes("com.example.ab"))
    }

    @Test func aPlainBundleIDMatchesTheWholeOfIt() {
        let behavior = behavior(#"["com.apple.Safari"]"#)
        #expect(behavior.excludes("com.apple.Safari"))
        #expect(behavior.excludes("com.apple.safari"))
        #expect(!behavior.excludes("com.apple.SafariTechnologyPreview"))
    }

    @Test func anEmptyListExcludesNothing() {
        #expect(!behavior("[]").excludes("com.apple.Safari"))
        #expect(!PerchConfig.default.behavior.excludes("com.apple.Safari"))
    }
}
