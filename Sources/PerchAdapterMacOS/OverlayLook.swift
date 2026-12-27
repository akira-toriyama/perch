// How the pills look: `[overlay]` and `[overlay.border]` in the terms of
// sill's pills.

import AppKit
import Effects
import PaletteKit
import PerchCore
import SwiftUI
import ThemeKitUI

@MainActor
struct OverlayLook {
    let palette: ResolvedPalette
    let shape: ThemedPillView.Shape
    let style: PillStyle
    /// Opacity of the fill of a pill.
    let surfaceAlpha: Double
    /// Whether the pills blur what is under them.
    let isFrosted: Bool
    /// The animated border, nil for none.
    let border: EffectSpec?
    let borderGlow: AnimatedBorderGlow
    /// Seconds for one turn of the border's colours, 0 to hold them.
    let borderCycle: Double

    /// Give it a config whose `random` is rolled (`rolledForActivation`).
    init(_ config: PerchConfig) {
        let overlay = config.overlay
        palette = .overlay(overlay)
        shape = .init(overlay.pillShape)
        isFrosted = overlay.blurEnabled
        // Without the blur, a fill this thin would leave the label unreadable.
        let alpha = Double(palette.backgroundAlpha ?? 1)
        surfaceAlpha = isFrosted ? alpha : min(alpha + 0.45, 1)

        var style = PillStyle(fontSize: overlay.fontSize, rimWidth: config.border.width)
        style.padding = EdgeInsets(
            top: 9, leading: 12 + shape.point, bottom: 9, trailing: 12)
        style.fitsFontBox = true
        style.cornerRadius = 10
        style.missAlpha = isFrosted ? 0.55 : 0.85
        style.signalAlpha = 0.95
        style.matchedGlow.radius = 3.5
        style.idleBarAlpha = 0.55
        style.badgeOffset = .zero
        style.badgeFont = .system(size: 10, weight: .semibold)
        // On the outline, as the other borders.
        style.rimInset = 0
        style.rimGlow = .init(radius: 3, alpha: 0.7)
        self.style = style

        border = shape == .underline ? nil : borderEffectFor(config.border.effect.rawValue)
        borderGlow = config.border.glow ? .bloom : .none
        borderCycle = config.border.cycleSeconds
    }

    /// The pill of `hint`, at rest.
    func pill(_ hint: Hint, _ placement: PillPlacement) -> ThemedPillCanvasView.Pill {
        let frame = hint.element.frame, label = hint.keys.uppercased()
        return switch placement {
        // The point of a tag lies outside of the element.
        case .elementTopLeft:
            .init(label: label, position: CGPoint(x: frame.minX - shape.point, y: frame.minY))
        case .elementCenter:
            .init(
                label: label,
                position: CGPoint(x: frame.midX - shape.point / 2, y: frame.midY),
                anchor: .center)
        }
    }

    func frame(of pill: ThemedPillCanvasView.Pill) -> CGRect {
        ThemedPillCanvasView.frame(of: pill, shape: shape, style: style, palette: palette)
    }

    /// What the blur under the pills is cut to. An underlined label has no fill,
    /// but without the blur it would lie bare on the app, white on white.
    func outline(of pills: [ThemedPillCanvasView.Pill]) -> Path {
        ThemedPillCanvasView.outline(
            of: pills, shape: shape == .underline ? .pill : shape, style: style, palette: palette)
    }
}

/// Where a pill goes on its element.
enum PillPlacement {
    /// The corner of a control, where it covers the least.
    case elementTopLeft
    /// The point that a cell of the grid clicks.
    case elementCenter
}

extension ThemedPillView.Shape {
    init(_ shape: PillShape) {
        self = switch shape {
        case .pill: .pill
        case .square: .square
        case .circle: .circle
        case .underline: .underline
        case .tag: .tag
        }
    }

    /// How much of the frame's left side is the point of the tag.
    fileprivate var point: CGFloat { self == .tag ? 6 : 0 }
}
