import Testing
@testable import PerchCore

/// What `configSpec` adds to the rules of sill: the text with a grammar of its
/// own, the fallbacks between keys, the tables whose names the user picks, and
/// the per-app resolvers.
@Suite struct ConfigBespokeTests {

    /// The config of `source`, and every line the log gets about it.
    private func parse(_ source: String) throws -> (config: PerchConfig, log: [String]) {
        let load = PerchConfig.file.load(text: source)
        let config = try #require(load.root)
        return (config, load.messages + config.notes)
    }

    // MARK: - [overlay].show-modifier-badge

    @Test(arguments: [
        ("off", ModifierBadgeStyle.off), ("glyph", .glyph), ("action", .action),
        ("true", .glyph), ("yes", .glyph), ("on", .glyph), ("1", .glyph),
        ("false", .off), ("no", .off), ("0", .off),
        (" Action ", .action), ("TRUE", .glyph), ("ON", .glyph),
    ])
    func aBadgeSpellingThatWorksIsValid(_ raw: String, _ want: ModifierBadgeStyle) throws {
        let (config, log) = try parse("[overlay]\nshow-modifier-badge = \"\(raw)\"")
        #expect(config.overlay.modifierBadge == want)
        #expect(log == [])
    }

    @Test(arguments: ["\"bogus\"", "\"\"", "true", "1"])
    func anyOtherBadgeIsOffAndReported(_ literal: String) throws {
        let (config, log) = try parse("[overlay]\nshow-modifier-badge = \(literal)")
        #expect(config.overlay.modifierBadge == .off)
        #expect(log.count == 1)
        #expect(log.first?.contains("overlay.show-modifier-badge") == true, "\(log)")
    }

    // MARK: - text that perch reads by a rule of its own

    /// What the daemon takes, `config --validate` takes: capitals, spaces around
    /// a name, and the other spellings of a color.
    @Test(arguments: [
        ("[hotkey]\nactive = \"Cmd+Alt+J\"", "[hotkey]\nactive = \"alt+cmd+j\""),
        ("[hotkey]\ncancel = \" Q \"", "[hotkey]\ncancel = \"q\""),
        ("[labels]\nalphabet = \"aaa BCB-12\"", "[labels]\nalphabet = \"abc\""),
        ("[overlay]\ntheme = \" Dracula \"", "[overlay]\ntheme = \"dracula\""),
        ("[overlay]\naccent = \" Accent \"", ""),
        ("[overlay]\naccent = \" #3B82F6 \"", "[overlay]\naccent = \"#3b82f6\""),
        ("[overlay]\npill-shape = \" Tag \"", "[overlay]\npill-shape = \"tag\""),
        ("[overlay]\npeek-key = \" TAB \"", "[overlay]\npeek-key = \"tab\""),
        ("[overlay.effect]\nintensity = \"Bold\"", "[overlay.effect]\nintensity = \"bold\""),
        ("[overlay.themes.Mine]\nfont = \" Menu \"", "[overlay.themes.mine]\nfont = \"menu\""),
        ("[overlay.themes.mine]\naccent = \" RED \"",
         "[overlay.themes.mine]\naccent = \"#ff0000\""),
        ("[chord]\nleader = \" Xy \"", "[chord]\nleader = \"x\""),
    ])
    func aSpellingThatWorksIsValid(_ written: String, _ means: String) throws {
        let (config, log) = try parse(written)
        #expect(log == [])
        #expect(try parse(means).config == config)
    }

    @Test(arguments: [
        ("[hotkey]\nactive = \"frob+j\"", "joined with `+`"),
        ("[hotkey]\ncancel = \"  \"", "write the name of a key"),
        ("[labels]\nalphabet = \"12-3\"", "it has no letters"),
        ("[overlay]\ntheme = \"no-such-theme\"", "no built-in theme or [overlay.themes.<name>] palette"),
        ("[overlay]\ntheme = \"dracul\"", "dracula"),
        ("[overlay]\naccent = \"not-a-color\"", "#rrggbb"),
        ("[overlay]\ncolour = \"red\"", "colour"),
    ])
    func whatNoRuleReadsIsReportedAndLeavesTheDefault(_ source: String, _ says: String) throws {
        let (config, log) = try parse(source)
        #expect(config == .default)
        #expect(log.count == 1)
        #expect(log.first?.contains(says) == true, "\(log)")
    }

    // MARK: - [behavior].roles / [behavior.web].roles

    @Test(arguments: [
        // neither key: the built-in list for both
        ("", PerchConfig.defaultRoles, PerchConfig.defaultRoles),
        // web unset: inherits the global list
        ("[behavior]\nroles = [\"Button\"]", ["Button"], ["Button"]),
        // the web section exists without the key: still inherits
        ("[behavior]\nroles = [\"Button\"]\n[behavior.web]", ["Button"], ["Button"]),
        // web set: its own list, whichever section comes first
        ("[behavior.web]\nroles = [\"Link\"]\n[behavior]\nroles = [\"Button\"]",
         ["Button"], ["Link"]),
        // web set, global not: only web changes
        ("[behavior.web]\nroles = [\"Link\"]", PerchConfig.defaultRoles, ["Link"]),
        // an explicit empty list is a value, not an absence
        ("[behavior.web]\nroles = []", PerchConfig.defaultRoles, []),
        // a wrong type is an absence
        ("[behavior]\nroles = \"Button\"\n[behavior.web]\nroles = 3",
         PerchConfig.defaultRoles, PerchConfig.defaultRoles),
    ])
    func rolesDecode(_ source: String, _ roles: [String], _ webRoles: [String]) {
        let behavior = decoded(source).behavior
        #expect(behavior.roles == roles)
        #expect(behavior.effectiveWebRoles == webRoles)
    }

    // MARK: - per-app effect resolvers

    private static let perAppEffects = """
        [behavior."com.all"]
        appear-effect  = "cascade"
        match-effect   = "drop"
        unmatch-effect = "shake"
        narrow-effect  = "rise"

        [behavior."com.match-only"]
        match-effect = "off"

        [behavior."com.typo"]
        appear-effect = "explode"
        min-size      = 9
        """

    @Test(arguments: [
        ("com.all" as String?, AppearEffect.cascade, MatchEffect.drop,
         UnmatchEffect.shake, MatchEffect.rise),
        // each unset key falls back on its own
        ("com.match-only", .bloom, .off, .vibrate, .explode),
        // an effect of another channel's vocabulary counts as unset
        ("com.typo", .bloom, .fade, .vibrate, .explode),
        ("com.unknown", .bloom, .fade, .vibrate, .explode),
        (nil, .bloom, .fade, .vibrate, .explode),
    ])
    func effectResolversPreferThePerAppKey(
        _ bundleID: String?, _ appear: AppearEffect, _ match: MatchEffect,
        _ unmatch: UnmatchEffect, _ narrow: MatchEffect
    ) {
        let behavior = decoded(Self.perAppEffects).behavior
        #expect(behavior.effectiveAppearEffect(for: bundleID, fallback: .bloom) == appear)
        #expect(behavior.effectiveMatchEffect(for: bundleID, fallback: .fade) == match)
        #expect(behavior.effectiveUnmatchEffect(for: bundleID, fallback: .vibrate) == unmatch)
        #expect(behavior.effectiveNarrowEffect(for: bundleID, fallback: .explode) == narrow)
    }

    // MARK: - [overlay.effect].narrow

    /// The two particle kinds draw as `fade`; the config keeps what the user
    /// wrote and says so once.
    @Test(arguments: MatchEffect.allCases)
    func narrowHasANoteOnlyForTheParticleKinds(_ kind: MatchEffect) throws {
        let (config, log) = try parse("[overlay.effect]\nnarrow = \"\(kind.rawValue)\"")
        #expect(config.effect.narrow == kind)
        let downgrades = kind == .fireworks || kind == .confetti
        #expect(log.count == (downgrades ? 1 : 0))
        #expect(log.allSatisfy {
            $0.contains("\"\(kind.rawValue)\"") && $0.contains("\"fade\"")
        })
    }

    // MARK: - [chord].leader

    @Test(arguments: [
        ("\",\"", ","), ("\" ; \"", ";"), ("\"Xy\"", "x"),
        ("\"\"", ""), ("\"   \"", ""), ("5", ""),
    ])
    func leaderIsTheFirstCharacter(_ literal: String, _ want: String) {
        #expect(decoded("[chord]\nleader = \(literal)").chord.leader == want)
    }

    // MARK: - tables whose names the user picks

    @Test func aPaletteCannotTakeTheNameOfABuiltInTheme() throws {
        let (config, log) = try parse("[overlay.themes.Dracula]\naccent = \"#ff8800\"")
        #expect(config == .default)
        #expect(log.count == 1)
        #expect(log.first?.contains("a built-in theme has this name") == true, "\(log)")
    }

    /// `[overlay].theme` finds a palette wherever the two stand in the file.
    @Test(arguments: [
        "[overlay]\ntheme = \"mine\"\n[overlay.themes.mine]",
        "[overlay.themes.mine]\n[overlay]\ntheme = \"mine\"",
    ])
    func thePlaceOfAPaletteDoesNotMatter(_ source: String) throws {
        let (config, log) = try parse(source)
        #expect(config.overlay.customThemeName == "mine")
        #expect(log == [])
    }

    @Test func aSynonymIsNeitherEmptyNorTheWordItself() throws {
        let (config, log) = try parse("""
            [search.synonyms]
            Close = ["Shut", "close", ""]
            quit = ["quit"]
            """)
        #expect(config.search.synonyms == ["close": ["shut"]])
        #expect(log == [])
    }
}
