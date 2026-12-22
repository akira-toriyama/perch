import Testing
import PerchCore

/// `random` stays in the config, and each activation rolls it.
struct RandomEffectTests {

    /// Enough rolls that a pool of five kinds gives the same one every time
    /// with a probability below 1e-40.
    private static let rolls = 64

    private func expectRolls<E: RandomizableEffect & Hashable>(_: E.Type) {
        for kind in E.allCases where kind != .random {
            #expect(kind.resolvingRandom() == kind)
        }
        let rolled = Set((0..<Self.rolls).map { _ in E.random.resolvingRandom() })
        #expect(rolled.count > 1, "\(E.self) always rolls \(rolled)")
        #expect(rolled.isDisjoint(with: [.off, .random]), "\(E.self)")
    }

    @Test func randomRollsToAConcreteKind() {
        expectRolls(MatchEffect.self)
        expectRolls(UnmatchEffect.self)
        expectRolls(AppearEffect.self)
        expectRolls(BorderEffect.self)
    }

    private let config = PerchConfig.parse("""
        [overlay.effect]
        appear = "random"
        match = "random"
        unmatch = "random"
        narrow = "random"

        [overlay.border]
        effect = "random"

        [behavior."com.example.app"]
        appear-effect = "random"
        min-size = 12
        """)

    @Test func theConfigKeepsRandom() {
        #expect(config.effect.appear == .random)
        #expect(config.effect.match == .random)
        #expect(config.effect.unmatch == .random)
        #expect(config.effect.narrow == .random)
        #expect(config.border.effect == .random)
        #expect(config.behavior.perApp["com.example.app"]?.appearEffect == .random)
    }

    @Test func eachActivationRollsAppearAndBorder() {
        let activations = (0..<Self.rolls).map { _ in config.rolledForActivation() }
        let appear = Set(activations.map(\.effect.appear))
        let border = Set(activations.map(\.border.effect))
        let perApp = Set(activations.map {
            $0.behavior.effectiveAppearEffect(
                for: "com.example.app", fallback: .off)
        })
        #expect(appear.count > 1 && appear.isDisjoint(with: [.off, .random]))
        #expect(border.count > 1 && border.isDisjoint(with: [.off, .random]))
        #expect(perApp.count > 1 && perApp.isDisjoint(with: [.off, .random]))
    }

    @Test func theRollLeavesTheRestAlone() {
        let rolled = config.rolledForActivation()
        #expect(rolled.effect.match == .random)
        #expect(rolled.effect.unmatch == .random)
        #expect(rolled.effect.narrow == .random)
        #expect(rolled.behavior.perApp["com.example.app"]?.minSize == 12)
        #expect(PerchConfig.default.rolledForActivation().effect.appear == .pop)
        #expect(PerchConfig.default.rolledForActivation().border.effect == .off)
    }
}
