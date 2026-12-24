// The picture of an `OverlayScene`, from the bottom: the blur, the pills, the
// pills that leave, the particles.

import Effects
import Palette
import PaletteKit
import SwiftUI
import ThemeKitUI

struct OverlayView: View {
    /// Nil shows nothing and runs no clock.
    let scene: OverlayScene?
    /// Another number for each scene that the window hands over.
    var drawing = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let scene {
            TimelineView(EffectClock(end: scene.restsAt, interval: scene.frameInterval)) { timeline in
                picture(of: scene, at: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    @ViewBuilder
    private func picture(of scene: OverlayScene, at now: Double) -> some View {
        let look = scene.look
        let pills = scene.pills(at: now)
        ZStack {
            if look.isFrosted, !pills.isEmpty { Frost(look: look, pills: pills) }
            // sill's own clock for the border runs at the display's rate. 30 Hz
            // looks the same on a colour that turns once in seconds, and costs
            // half or a quarter of it.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !turnsBorder(look))) { timeline in
                canvas(pills, look, phase: turnsBorder(look)
                    ? borderPhase(timeline.date.timeIntervalSinceReferenceDate, look) : 0)
            }
            // A view of its own for each picture that stays. In a VM whose window
            // server was at 100% CPU, the layer of a `Canvas` kept the old pills
            // when they changed, and drawing into it again did not help. A new
            // layer had the right ones.
            .id(Picture(drawing: drawing, isAtRest: now >= scene.restsAt))
            let leaving = scene.leavingPills(at: now)
            if !leaving.isEmpty { canvas(leaving, look, phase: 0) }
            let particles = scene.particles(at: now)
            if !particles.isEmpty { Particles(particles: particles) }
        }
    }

    private struct Picture: Hashable {
        let drawing: Int
        let isAtRest: Bool
    }

    private func canvas(
        _ pills: [ThemedPillCanvasView.Pill], _ look: OverlayLook, phase: Double
    ) -> some View {
        ThemedPillCanvasView(
            palette: look.palette, pills: pills, shape: look.shape, style: look.style,
            surfaceAlpha: look.surfaceAlpha, elevated: false,
            borderGlow: look.borderGlow, borderCycleSeconds: borderPeriod(look),
            cyclesColors: look.borderCycle > 0,
            previewFrozen: true, previewPhase: phase)
    }

    private func turnsBorder(_ look: OverlayLook) -> Bool {
        look.border != nil && look.borderCycle > 0 && !reduceMotion
    }

    /// sill turns the colours once a second at most.
    private func borderPeriod(_ look: OverlayLook) -> Double { max(1, look.borderCycle) }

    private func borderPhase(_ now: Double, _ look: OverlayLook) -> Double {
        (now / borderPeriod(look)).truncatingRemainder(dividingBy: 1)
    }
}

/// One date per frame until `end`, then none: an overlay at rest has no clock.
struct EffectClock: TimelineSchedule, Equatable {
    /// Seconds since the reference date.
    let end: Double
    let interval: Double

    func entries(from start: Date, mode: TimelineScheduleMode) -> some Sequence<Date> {
        let end = Date(timeIntervalSinceReferenceDate: end)
        // The last entry is `end` itself, where everything is in place.
        return sequence(first: start) { date in
            date < end ? min(date + interval, end) : nil
        }
    }
}

/// One blur of what is under the panel, cut to the pills. A blur per pill would
/// be a view per pill.
private struct Frost: View {
    let look: OverlayLook
    let pills: [ThemedPillCanvasView.Pill]

    private struct Outline: Shape {
        let path: Path
        func path(in rect: CGRect) -> Path { path }
    }

    var body: some View {
        // Only the material: the canvas draws the fill of each pill. The pills are
        // cut out by a clip and not by the backdrop's own shape. sill draws that
        // shape into an image as large as the panel each time it changes, which
        // took a third of the time of a key press with 200 pills.
        ThemedBackdropView(
            palette: look.palette.with(
                background: .some(nil), backgroundAlpha: .some(nil),
                vibrancyMaterial: .some(.hudWindow)),
            in: Rectangle())
            .clipShape(Outline(path: look.outline(of: pills)))
    }
}

private struct Particles: View {
    let particles: [ResolvedParticle]

    var body: some View {
        Canvas { context, _ in
            for particle in particles {
                let color = HexColor(particle.color)
                context.fill(
                    Path(ellipseIn: CGRect(x: particle.x, y: particle.y, width: 0, height: 0)
                        .insetBy(dx: -particle.radius, dy: -particle.radius)),
                    with: .color(Color(
                        .sRGB, red: color.r, green: color.g, blue: color.b,
                        opacity: particle.alpha)))
            }
        }
    }
}
