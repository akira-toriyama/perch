import Testing
@testable import PerchCore

struct WalkPolicyTests {

    private let config = decoded("""
        [behavior]
        roles = ["Button", "Link"]
        min-size = 6

        [behavior.web]
        roles = ["Link"]

        [behavior."com.example.dense"]
        roles = ["Row"]
        min-size = 20

        [regional]
        min-width = 300
        min-height = 120
        """)

    @Test func hintModeTakesTheGlobalValues() {
        let policy = WalkPolicy.hints(config.behavior, for: "com.example.other")
        #expect(policy == WalkPolicy(
            nativeRoles: ["Button", "Link"], webRoles: ["Link"],
            minWidth: 6, minHeight: 6, requirePress: true))
    }

    @Test func anOverrideOfTheAppWins() {
        let policy = WalkPolicy.hints(config.behavior, for: "com.example.dense")
        #expect(policy == WalkPolicy(
            nativeRoles: ["Row"], webRoles: ["Link"],
            minWidth: 20, minHeight: 20, requirePress: true))
    }

    @Test func aWebAreaHasItsOwnRoles() {
        let policy = WalkPolicy.hints(config.behavior, for: "com.example.other")
        #expect(policy.accepts(role: "Button", inWebArea: false))
        #expect(!policy.accepts(role: "Button", inWebArea: true))
        #expect(policy.accepts(role: "Link", inWebArea: true))
    }

    /// An element without a role has the empty one.
    @Test func anEmptyStringInTheListNamesNoRole() {
        let behavior = decoded("[behavior]\nroles = [\"Button\", \"\"]").behavior
        let policy = WalkPolicy.hints(behavior, for: "com.example.other")
        #expect(policy.accepts(role: "Button", inWebArea: true))
        #expect(!policy.accepts(role: "", inWebArea: false))
        #expect(!policy.accepts(role: "", inWebArea: true))
    }

    @Test func regionalModeLabelsContainersEverywhere() {
        let policy = WalkPolicy.regions(config.regional)
        #expect(policy == WalkPolicy(
            nativeRoles: AXRoles.regionalRoles, webRoles: AXRoles.regionalRoles,
            minWidth: 300, minHeight: 120, requirePress: false))
        #expect(policy.accepts(role: "Article", inWebArea: true))
        #expect(!policy.accepts(role: "Button", inWebArea: false))
    }

    // MARK: AXRoles

    @Test func aRoleLosesOnlyItsPrefix() {
        #expect(AXRoles.bare("AXButton") == "Button")
        #expect(AXRoles.bare("Button") == "Button")
        #expect(AXRoles.bare("TextAXField") == "TextAXField")
        #expect(AXRoles.bare("") == "")
    }

    /// A role is compared without its prefix, so one with it would match nothing.
    @Test func noRegionalRoleHasThePrefix() {
        #expect(AXRoles.regionalRoles.allSatisfy { AXRoles.bare($0) == $0 })
    }
}
