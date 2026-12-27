// What a search mode shows: the query at the top of the display, and a numbered
// pill for each match. Nothing moves, so there is no clock.

import AppKit
import PaletteKit
import PerchCore
import SwiftUI

/// `[overlay]` in the terms of `SearchView`. Its pills are not those of
/// `OverlayLook`: a match is filled with the accent, and has no frost, effect,
/// badge or `pill-shape`.
@MainActor
struct SearchLook {
    /// The query, and the digit of a match.
    let font: Font
    /// The title and the shortcut of a match.
    let smallFont: Font
    /// The height of the tallest glyph of `font`.
    let fontHeight: CGFloat
    let text: Color
    let shortcut: Color
    let queryPlate: Plate
    let matchPlate: Plate
    let showsShortcuts: Bool

    /// What lies behind a text.
    struct Plate: View {
        let radius: CGFloat
        let fill: Color
        let border: Color
        let borderWidth: CGFloat

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
            shape.fill(fill).stroke(border, lineWidth: borderWidth)
        }
    }

    init(_ config: OverlayConfig) {
        let palette = ResolvedPalette.overlay(config)
        let label = palette.labelFont(size: config.fontSize)
        font = Font(label as CTFont)
        smallFont = Font(palette.labelFont(size: config.fontSize - 1) as CTFont)
        fontHeight = label.boundingRectForFont.height.rounded(.up)
        text = Color(nsColor: palette.foreground)
        shortcut = Color(nsColor: palette.foreground.withAlphaComponent(0.65))
        queryPlate = Plate(
            radius: 12,
            fill: Color(nsColor: (palette.background ?? .clear)
                .withAlphaComponent(min((palette.backgroundAlpha ?? 1) + 0.4, 1))),
            border: Color(nsColor: palette.primary.withAlphaComponent(0.9)), borderWidth: 2)
        matchPlate = Plate(
            radius: 10,
            fill: Color(nsColor: palette.primary.withAlphaComponent(0.85)),
            border: .white.opacity(0.4), borderWidth: 1)
        showsShortcuts = config.showShortcuts
    }
}

/// Fills the panel of `display`.
struct SearchView: View {
    let look: SearchLook
    let query: String
    let matches: [UIElement]
    let renderMode: SearchRenderMode
    let display: OverlayArea

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 10) {
                queryStrip
                if case .verticalList = renderMode, !matches.isEmpty { list }
            }
            .padding(.top, 24)
            if case .pillsOverElements = renderMode {
                OnElements(corners: matches.map { display.local($0.frame.origin) }) {
                    ForEach(matches.indices, id: \.self) { i in
                        match(i).padding(.horizontal, 10).background(look.matchPlate)
                    }
                }
            }
        }
        // With no minimum, a list longer than the display would push the query off
        // its top.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    private var queryStrip: some View {
        line(Text(verbatim: "🔍  " + (query.isEmpty ? "search…" : query)).font(look.font))
            .frame(height: look.fontHeight + 18)
            .padding(.horizontal, 14)
            .background(look.queryPlate)
    }

    /// The pills of the list are as wide as the longest title and the longest
    /// shortcut side by side, so that the shortcuts end at one edge.
    private var list: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 6) {
            ForEach(matches.indices, id: \.self) { i in
                GridRow {
                    match(i)
                    if look.showsShortcuts, let shortcut = matches[i].shortcut {
                        line(Text(verbatim: shortcut).font(look.smallFont), look.shortcut)
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .background {
            VStack(spacing: 6) { ForEach(matches.indices, id: \.self) { _ in look.matchPlate } }
        }
    }

    /// The digit and the title of a match, as high as its pill.
    private func match(_ i: Int) -> some View {
        line(Text("\(Text(verbatim: "\(i + 1)").font(look.font))\(Text(verbatim: " " + Self.title(of: matches[i])).font(look.smallFont))"))
            .frame(height: look.fontHeight + 14)
    }

    /// One line at its full length, a point above the middle of its plate.
    private func line(_ text: Text, _ color: Color? = nil) -> some View {
        text.foregroundStyle(color ?? look.text).lineLimit(1).fixedSize().offset(y: -1)
    }

    /// Cut, because the path of a menu item can be wider than the display.
    static func title(of element: UIElement) -> String {
        element.label.isEmpty ? element.role.lowercased() : String(element.label.prefix(64))
    }
}

/// Puts the top-left corner of each pill at its corner, or as near to it as the
/// pill is 6 pt inside the display.
private struct OnElements: Layout {
    let corners: [CGPoint]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (pill, corner) in zip(subviews, corners) {
            let size = pill.sizeThatFits(.unspecified)
            pill.place(
                at: CGPoint(
                    x: bounds.minX + min(max(corner.x, 6), bounds.width - size.width - 6),
                    y: bounds.minY + min(max(corner.y, 6), bounds.height - size.height - 6)),
                proposal: .unspecified)
        }
    }
}
