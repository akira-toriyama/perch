// How the pills move, in numbers. The curves and the closed forms are sill's
// (`Effects`); what is here is how far, how long and which kind.

import Effects
import Motion
import Palette
import PerchCore

/// `[overlay.effect]` for one activation, with the overrides of its app.
struct OverlayEffects: Equatable {
    /// How the pills move on a miss, while they are red.
    enum Miss: Equatable {
        case exit(ExitEffect)
        /// sill has this one as a `Jitter`, not as an exit.
        case shake
    }

    var appear = EntranceEffect.off
    var match = ExitEffect.off
    /// Nil when nothing is animated, not even the red flash.
    var miss: Miss?
    var narrow = ExitEffect.off
    var intensity = EffectIntensity.normal
    /// Multiplies every duration and delay.
    var durationScale = 1.0

    /// Nothing moves.
    static let none = OverlayEffects()

    init() {}

    /// Give it a config whose `random` is rolled for the activation
    /// (`rolledForActivation`). `match` and `narrow` stay `random` and are
    /// rolled when they play.
    init(_ config: PerchConfig, bundleID: String?) {
        guard config.overlay.animEnabled else { return }
        let app = config.behavior, effect = config.effect
        appear = EntranceEffect(
            app.effectiveAppearEffect(for: bundleID, fallback: effect.appear))
        match = ExitEffect(
            app.effectiveMatchEffect(for: bundleID, fallback: effect.match))
        miss = Miss(
            app.effectiveUnmatchEffect(for: bundleID, fallback: effect.unmatch))
        narrow = ExitEffect(
            app.effectiveNarrowEffect(for: bundleID, fallback: effect.narrow))
        intensity = effect.intensity
        durationScale = effect.durationScale
    }
}

// perch's names are sill's (`theEffectNamesAreSills` in the tests).

extension EntranceEffect {
    init(_ effect: AppearEffect) { self = Self(rawValue: effect.rawValue) ?? .off }
}

extension ExitEffect {
    init(_ effect: MatchEffect) { self = Self(rawValue: effect.rawValue) ?? .off }
}

extension OverlayEffects.Miss {
    /// An overlay ends with its first miss, so `random` is rolled here. sill's
    /// own roll does not know `shake`.
    init(_ effect: UnmatchEffect) {
        let effect = effect.resolvingRandom()
        self = effect == .shake ? .shake : .exit(ExitEffect(rawValue: effect.rawValue) ?? .off)
    }
}

// MARK: - The numbers

extension EntranceTuning {
    static let pill = EntranceTuning(
        popScale: 0.85, cascadeScale: 0.6, bloomScale: 0.4,
        dropDistance: 40, easing: .easeOutCubic)
}

extension ExitTuning {
    /// The pill that was picked, and one that the prefix has ruled out.
    static let pill = pill(fade: .easeOutCubic, vibrateEndAlpha: 0.4)
    /// Every pill after a key that no label has.
    static let miss = pill(fade: .linear, vibrateEndAlpha: 1)

    private static func pill(
        fade: ThemedTransition.Easing, vibrateEndAlpha: Double
    ) -> ExitTuning {
        func move(_ amount: Double) -> Move {
            Move(amount, easing: .easeOutCubic, fade: .easeOutCubic)
        }
        return ExitTuning(
            fade: fade,
            explode: move(0.4), drop: move(120), rise: move(120), slide: move(160),
            vibrate: Jitter(
                x: .init(amplitude: 3, frequency: 6),
                y: .init(amplitude: 3, frequency: 7, phase: 0.25),
                endAlpha: vibrateEndAlpha),
            // The pill stays under its particles.
            burst: .init { _ in 0 })
    }
}

extension Jitter {
    static let shake = Jitter(x: .init(amplitude: 4, frequency: 3), endAlpha: 1)
}

extension ExitEffect {
    /// How long the picked pill plays it, before `duration-scale`.
    var matchDuration: Double {
        switch self {
        case .off, .random: 0
        case .fade: 0.12
        case .explode: 0.14
        case .drop, .rise, .slideLeft, .slideRight: 0.18
        case .vibrate: 0.2
        case .fireworks, .confetti: 0.22
        }
    }

    /// What flies off, 4 to 30 of them from each pill. The numbers are
    /// perch's own: sill's bursts are for one big moment, these for a glance.
    var emission: ParticleEmission? {
        switch self {
        case .fireworks:
            ParticleEmission(
                count: 14, countLimits: 4...30, launch: .radial(speed: 120...260),
                gravity: 360, radius: 1.5...3, shape: .dot)
        case .confetti:
            ParticleEmission(
                count: 18, countLimits: 4...30, launch: .cone(vx: -120...120, vy: 20...160),
                gravity: 900, radius: 1.5...3, shape: .dot)
        default: nil
        }
    }
}
