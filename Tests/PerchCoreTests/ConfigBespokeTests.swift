import Testing
@testable import PerchCore

/// The decode branches `configSpec` does not drive on its own: the fallbacks
/// between keys, the per-app resolvers, the warnings a parse leaves in the
/// log, and the `parse` grammar of perch's own enums.
@Suite struct ConfigBespokeTests {

    /// Parse `source`, returning the config and every warning it logged.
    private func parse(_ source: String) -> (config: PerchConfig, warnings: [String]) {
        var warnings: [String] = []
        let config = PerchConfig.parse(source, warn: { warnings.append($0) })
        return (config, warnings)
    }

    // MARK: - [overlay].show-modifier-badge

    @Test(arguments: [
        ("off", ModifierBadgeStyle.off), ("glyph", .glyph), ("action", .action),
        ("true", .glyph), ("yes", .glyph), ("on", .glyph), ("1", .glyph),
        ("false", .off), ("no", .off), ("0", .off),
        (" Action ", .action), ("TRUE", .glyph),
        ("bogus", .off), ("", .off),
    ])
    func badgeStringDecodes(_ raw: String, _ want: ModifierBadgeStyle) {
        let (config, warnings) = parse("[overlay]\nshow-modifier-badge = \"\(raw)\"")
        #expect(config.overlay.modifierBadge == want)
        #expect(warnings == [])
    }

    @Test(arguments: ["true", "false"])
    func badgeBareBoolFallsBackToOffWithAWarning(_ literal: String) {
        let (config, warnings) = parse("[overlay]\nshow-modifier-badge = \(literal)")
        #expect(config.overlay.modifierBadge == .off)
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("show-modifier-badge") == true)
    }

    /// The schema's domain and the decode come from one list, so a spelling
    /// the daemon loads is never a `config --validate` error.
    @Test func everyBadgeSpellingTheDecodeTakesValidates() throws {
        for raw in ["off", "glyph", "action",
                    "true", "yes", "on", "1", "false", "no", "0"] {
            #expect(ModifierBadgeStyle.parse(raw) != nil, "\(raw)")
            #expect(try PerchConfig.validate(
                "[overlay]\nshow-modifier-badge = \"\(raw)\"") == [], "\(raw)")
        }
        for raw in ModifierBadgeStyle.acceptedSpellings {
            #expect(ModifierBadgeStyle.parse(raw) != nil, "\(raw)")
        }
    }

    // MARK: - [behavior].roles / [behavior.web].roles

    @Test(arguments: [
        // neither key: the built-in list for both
        ("", PerchConfig.defaultRoles, PerchConfig.defaultRoles),
        // web unset: inherits the global list
        ("[behavior]\nroles = [\"Button\", \"\"]", ["Button"], ["Button"]),
        // the web section exists without the key: still inherits
        ("[behavior]\nroles = [\"Button\"]\n[behavior.web]", ["Button"], ["Button"]),
        // web set: its own list, whichever section comes first
        ("[behavior.web]\nroles = [\"Link\", \"\"]\n[behavior]\nroles = [\"Button\"]",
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
        let behavior = parse(source).config.behavior
        #expect(behavior.roles == roles)
        #expect(behavior.webRoles == webRoles)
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
        let behavior = parse(Self.perAppEffects).config.behavior
        #expect(behavior.effectiveAppearEffect(for: bundleID, fallback: .bloom) == appear)
        #expect(behavior.effectiveMatchEffect(for: bundleID, fallback: .fade) == match)
        #expect(behavior.effectiveUnmatchEffect(for: bundleID, fallback: .vibrate) == unmatch)
        #expect(behavior.effectiveNarrowEffect(for: bundleID, fallback: .explode) == narrow)
    }

    // MARK: - [overlay.effect].narrow

    /// The two particle kinds draw as `fade`; the config keeps what the user
    /// wrote and says so once.
    @Test(arguments: MatchEffect.allCases)
    func narrowWarnsOnlyOnTheParticleKinds(_ kind: MatchEffect) {
        let (config, warnings) = parse("[overlay.effect]\nnarrow = \"\(kind.rawValue)\"")
        #expect(config.effect.narrow == kind)
        let downgrades = kind == .fireworks || kind == .confetti
        #expect(warnings.count == (downgrades ? 1 : 0))
        #expect(warnings.allSatisfy {
            $0.contains("\"\(kind.rawValue)\"") && $0.contains("\"fade\"")
        })
    }

    // MARK: - [chord].leader

    @Test(arguments: [
        ("\",\"", ","), ("\" ; \"", ";"), ("\"Xy\"", "x"),
        ("\"\"", ""), ("\"   \"", ""), ("5", ""),
    ])
    func leaderIsTheFirstCharacter(_ literal: String, _ want: String) {
        #expect(parse("[chord]\nleader = \(literal)").config.chord.leader == want)
    }

    // MARK: - retired keys and shadowed names warn

    @Test(arguments: [
        ("[overlay.border]\ncolor-cycle-ms = 5000", "5000ms → 5.0s"),
        ("[overlay.border]\ncolor-cycle-ms = 200000", "200000ms → 3.0s"),
        ("[overlay.border]\ncolor-cycle-ms = 5000\ncolor-cycle-seconds = 7",
         "color-cycle-seconds takes precedence"),
        ("[overlay.theme.mine]\naccent = \"#ff8800\"", "[overlay.themes.mine]"),
        ("[overlay.themes.dracula]\naccent = \"#ff8800\"", "shadows a built-in"),
    ])
    func retiredOrShadowedConfigWarnsOnce(_ source: String, _ says: String) {
        let (config, warnings) = parse(source)
        #expect(config.overlay.customPalettes.isEmpty)
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains(says) == true, "\(warnings)")
    }

    // MARK: - enum grammar

    /// Every enum key takes its case names trimmed and case-insensitive, and
    /// nothing else.
    private func expectGrammar<E: CaseIterable & RawRepresentable & Equatable>(
        _ parse: (String) -> E?
    ) where E.RawValue == String {
        for value in E.allCases {
            #expect(parse(value.rawValue) == value)
            #expect(parse("  \(value.rawValue.uppercased()) ") == value)
        }
        for bad in ["", "none", "bogus", "slide left"] {
            #expect(parse(bad) == nil, "\(E.self) \(bad)")
        }
    }

    @Test func enumsParseTheirCaseNames() {
        expectGrammar(PillShape.parse)
        expectGrammar(MatchEffect.parse)
        expectGrammar(UnmatchEffect.parse)
        expectGrammar(AppearEffect.parse)
        expectGrammar(BorderEffect.parse)
        expectGrammar(ModifierBadgeStyle.parse)
    }
}
