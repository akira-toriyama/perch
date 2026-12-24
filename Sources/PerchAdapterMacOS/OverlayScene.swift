// What the overlay shows, as a function of the time. Nothing here has a
// clock or knows a window: the same scene at the same time is the same
// picture.

import AppKit
import CoreGraphics
import Effects
import Motion
import PerchCore
import ThemeKitUI

/// The pills of one activation and what moves them. Coordinates are those of
/// the hints (CG: y down from the top left of the primary display) until
/// `part(on:)` makes them local to a display. Times are in seconds of any one
/// clock.
@MainActor
struct OverlayScene {
    typealias Pill = ThemedPillCanvasView.Pill

    /// A pill at rest, and the rectangle that it covers there.
    private struct Placed {
        let keys: String
        var pill: Pill
        var frame: CGRect
        /// Its place in the order of `appear`.
        let index: Int
    }

    /// The pills that one key has ruled out, on their way off.
    private struct Leaving {
        var pills: [Placed]
        let effect: ExitEffect
        let start: Double
    }

    /// How the overlay ends.
    private enum Ending {
        case miss(OverlayEffects.Miss, start: Double)
        case match(keys: String, ExitEffect, start: Double)
    }

    private static let appearDuration = 0.15
    private static let missDuration = 0.2
    private static let narrowDuration = 0.18

    private(set) var look: OverlayLook
    private(set) var effects: OverlayEffects
    private let placement: PillPlacement
    private var hints: [Hint] = []
    private var typed = ""
    private var pills: [Placed] = []
    private var appearedAt = 0.0
    private var leaving: [Leaving] = []
    /// How many pills the other displays draw, in a `part(on:)`.
    private var drawnElsewhere = 0
    private var ending: Ending?
    private var burst: ParticleBurst?
    /// The text in the corner of every pill, nil for none.
    var badge: String?

    init(
        _ hints: [Hint], look: OverlayLook, effects: OverlayEffects,
        placement: PillPlacement, now: Double
    ) {
        self.look = look
        self.effects = effects
        self.placement = placement
        appear(hints, now: now)
    }

    // MARK: - What happens to it

    /// Show `hints` as if the overlay came up with them.
    mutating func appear(_ hints: [Hint], now: Double) {
        pills = []
        leaving = []
        place(hints, typed: "")
        appearedAt = now
    }

    /// Show `hints`, whose labels start with `typed`. The pills of the others
    /// leave.
    mutating func narrow(to hints: [Hint], typed: String, now: Double) {
        let staying = Set(hints.map(\.keys))
        let gone = pills.filter { !staying.contains($0.keys) }
        place(hints, typed: typed)

        dropTheGone(now: now)
        for i in leaving.indices { leaving[i].pills.removeAll { staying.contains($0.keys) } }
        var effect = effects.narrow.rolled()
        // Hundreds of pills leave at once, too many for a burst from each.
        if effect.emission != nil { effect = .fade }
        guard effect != .off, !gone.isEmpty else { return }
        leaving.append(Leaving(
            pills: gone.map { placed in
                var placed = placed
                placed.pill = Pill(
                    label: placed.pill.label, position: placed.pill.position,
                    anchor: placed.pill.anchor)
                return placed
            },
            effect: effect, start: now))
    }

    /// Nothing draws them any more, and `frameInterval` would still count them.
    private mutating func dropTheGone(now: Double) {
        let duration = scaled(Self.narrowDuration)
        leaving.removeAll { now >= $0.start + duration }
    }

    /// The keys match no label: turn every pill red.
    mutating func miss(now: Double) {
        guard let motion = effects.miss else { return }
        dropTheGone(now: now)
        ending = .miss(motion, start: now)
        for i in pills.indices {
            pills[i].pill.state = .miss
            pills[i].pill.typedCount = 0
            pills[i].pill.borderEffect = nil
        }
        if case .exit(let effect) = motion {
            throwParticles(effect, from: pills, duration: Self.missDuration, now: now)
        }
    }

    /// Play the effect of the pill that was picked.
    mutating func match(_ hint: Hint, now: Double) {
        let effect = effects.match.rolled()
        dropTheGone(now: now)
        ending = .match(keys: hint.keys, effect, start: now)
        throwParticles(
            effect, from: pills.filter { $0.keys == hint.keys },
            duration: effect.matchDuration, now: now)
    }

    /// Draw with a new config from now on. An overlay that is ending keeps the
    /// one it has.
    mutating func restyle(_ look: OverlayLook, _ effects: OverlayEffects, now: Double) {
        guard ending == nil else { return }
        // Pills that are in place do not come up again with the new effect.
        if now >= restsAt { appearedAt = -.infinity }
        self.look = look
        self.effects = effects
        place(hints, typed: typed)
    }

    private mutating func place(_ hints: [Hint], typed: String) {
        let index = Dictionary(
            pills.map { ($0.keys, $0.index) }, uniquingKeysWith: { first, _ in first })
        self.hints = hints
        self.typed = typed
        pills = hints.enumerated().map { i, hint in
            var pill = look.pill(hint, placement)
            if !typed.isEmpty, hint.keys.hasPrefix(typed) {
                pill.typedCount = typed.count
                pill.state = .matched
            }
            // sill would draw it in place of the border and the glow of a match.
            if pill.state != .matched { pill.borderEffect = look.border }
            return Placed(
                keys: hint.keys, pill: pill, frame: look.frame(of: pill),
                index: index[hint.keys] ?? i)
        }
    }

    private mutating func throwParticles(
        _ effect: ExitEffect, from pills: [Placed], duration: Double, now: Double
    ) {
        guard let emission = effect.emission else { return }
        burst = rollBurst(
            emission: emission, from: pills.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) },
            colors: [0xFFD700, 0xFF6EC7, 0x00E5FF, look.palette.primary.rgbHex],
            intensity: effects.intensity, now: now, duration: scaled(duration))
    }

    private func scaled(_ duration: Double) -> Double { duration * effects.durationScale }

    // MARK: - What it looks like

    /// When the ending is over and the overlay goes away. Nil before a miss or
    /// a match.
    var endsAt: Double? {
        switch ending {
        case .miss(_, let start): start + scaled(Self.missDuration)
        case .match(_, let effect, let start): start + scaled(effect.matchDuration)
        case nil: nil
        }
    }

    /// When the last thing that moves comes to rest. The animated border does
    /// not count.
    var restsAt: Double {
        var end = appearedAt
        if effects.appear != .off {
            let last = pills.map(\.index).max() ?? 0
            end += scaled(Self.appearDuration) + appearDelay(last)
        }
        for group in leaving { end = max(end, group.start + scaled(Self.narrowDuration)) }
        return max(end, endsAt ?? 0)
    }

    /// Seconds from one frame of an effect to the next. With hundreds of pills a
    /// frame takes longer than 1/60 s to draw. The main thread would draw one after
    /// the other until the effect is over, and a key would wait for all of them.
    /// It draws every display, so the pills of all of them count.
    var frameInterval: Double { drawn + drawnElsewhere > 100 ? 1.0 / 30 : 1.0 / 60 }

    /// Every pill is drawn in each frame, also one that does not move.
    private var drawn: Int { pills.count + leaving.reduce(0) { $0 + $1.pills.count } }

    /// The pills that can be typed.
    func pills(at now: Double) -> [Pill] {
        pills.map { placed in
            var frame = resolveEntrance(
                effects.appear,
                progress: progress(
                    from: appearedAt + appearDelay(placed.index), Self.appearDuration, now),
                tuning: .pill, intensity: effects.intensity)
            switch ending {
            case .miss(.shake, let start):
                frame = frame + resolveJitter(
                    .shake, progress: progress(from: start, Self.missDuration, now),
                    intensity: effects.intensity)
            case .miss(.exit(let effect), let start):
                frame = frame + resolveExit(
                    effect, progress: progress(from: start, Self.missDuration, now),
                    tuning: .miss, intensity: effects.intensity)
            case .match(placed.keys, let effect, let start):
                frame = frame + resolveExit(
                    effect, progress: progress(from: start, effect.matchDuration, now),
                    tuning: .pill, intensity: effects.intensity)
            case .match, nil: break
            }
            var pill = placed.pill.moved(frame)
            pill.badge = badge
            return pill
        }
    }

    /// The pills that a key has ruled out.
    func leavingPills(at now: Double) -> [Pill] {
        leaving.filter { now < $0.start + scaled(Self.narrowDuration) }.flatMap { group in
            let frame = resolveExit(
                group.effect, progress: progress(from: group.start, Self.narrowDuration, now),
                tuning: .pill, intensity: effects.intensity)
            return group.pills.map { $0.pill.moved(frame) }
        }
    }

    func particles(at now: Double) -> [ResolvedParticle] {
        burst.map { resolveParticles($0, now: now) } ?? []
    }

    private func appearDelay(_ index: Int) -> Double {
        scaled(entranceDelay(effects.appear, index: index, step: 0.03))
    }

    private func progress(from start: Double, _ duration: Double, _ now: Double) -> Double {
        ThemedTransition.progress(now: now, start: start, duration: scaled(duration))
    }

    // MARK: - One display's part

    /// The pills that reach into `display`, a CG frame, at places counted from
    /// its corner. A pill across the edge of two displays is on both.
    func part(on display: CGRect) -> OverlayScene {
        var part = self
        func visible(_ pills: [Placed]) -> [Placed] {
            pills.filter { $0.frame.intersects(display) }.map { placed in
                var placed = placed
                placed.pill.position.x -= display.minX
                placed.pill.position.y -= display.minY
                placed.frame = placed.frame.offsetBy(dx: -display.minX, dy: -display.minY)
                return placed
            }
        }
        part.pills = visible(pills)
        for i in part.leaving.indices { part.leaving[i].pills = visible(leaving[i].pills) }
        part.drawnElsewhere = drawn - part.drawn
        part.burst = burst.map { burst in
            ParticleBurst(
                particles: burst.particles.compactMap { particle in
                    guard display.contains(CGPoint(x: particle.x0, y: particle.y0)) else { return nil }
                    var particle = particle
                    particle.x0 -= display.minX
                    particle.y0 -= display.minY
                    return particle
                },
                startedAt: burst.startedAt, duration: burst.duration,
                gravity: burst.gravity, emission: burst.emission)
        }
        return part
    }

    var isEmpty: Bool { pills.isEmpty }
    var count: Int { pills.count }
}

extension TransitionFrame {
    /// Both movements at once.
    fileprivate static func + (a: Self, b: Self) -> Self {
        Self(dx: a.dx + b.dx, dy: a.dy + b.dy, scale: a.scale * b.scale, alpha: a.alpha * b.alpha)
    }
}

extension ThemedPillCanvasView.Pill {
    fileprivate func moved(_ frame: TransitionFrame) -> Self {
        var pill = self
        pill.transform = CGAffineTransform(
            a: frame.scale, b: 0, c: 0, d: frame.scale, tx: frame.dx, ty: frame.dy)
        pill.opacity = frame.alpha
        return pill
    }
}

extension NSColor {
    /// `0xRRGGBB` in sRGB. A particle takes its colour that way.
    fileprivate var rgbHex: UInt32 {
        guard let c = usingColorSpace(.sRGB) else { return 0xFFFFFF }
        func byte(_ x: CGFloat) -> UInt32 { UInt32((min(1, max(0, x)) * 255).rounded()) }
        return byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent)
    }
}
