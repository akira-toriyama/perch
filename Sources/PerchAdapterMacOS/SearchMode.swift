// Search mode — type to fuzzy-match `AXTitle` substrings across
// every clickable element in the frontmost app, then press a
// digit (1-9) to fire the action against the corresponding match.
//
// Why a separate mode: hint-mode's "type a label" UX hits a hard
// ceiling on apps with thousands of clickables (Xcode, Logic) —
// the alphabet runs out before you find the thing you wanted.
// Search mode flips the model: name what you want, perch shows
// you only the matches.
//
// Bindings (active while search mode is up):
//   any letter / digit / punctuation / space  ⇒ append to query
//   backspace                                 ⇒ drop last char
//   1..9 PROVIDED there's a current match     ⇒ activate match[N-1]
//                                              (default `.press`,
//                                              modifier→action mode
//                                              same as hint mode)
//   enter                                     ⇒ activate match[0]
//   esc / configured cancel key               ⇒ exit silently
//
// `SearchKeys` in Core decides what each key does.
//
// Visual: a centered "🔍 query" pill at the top of the screen +
// one digit-labelled pill per match, positioned over the AX
// frame of each. Reuses the visual recipe from OverlayWindow.

import ApplicationServices
import AppKit
import CoreGraphics
import Foundation
import PaletteKit
import PerchCore

/// How `SearchMode` paints its matches. The query strip + filter
/// pipeline are identical; the only thing that varies is whether
/// matches get positioned over an on-screen frame or stacked into
/// a centred list. Picked per entry so the same code can drive
/// `overlay --search` (pills over visible elements) and `overlay --menu` (list,
/// because menu items have no visible frame until opened).
public enum SearchRenderMode: Sendable {
    /// One numbered pill placed over each match's AX frame
    /// (current `overlay --search` behaviour).
    case pillsOverElements
    /// A centred vertical list of matches under the query strip.
    /// Used by `overlay --menu` (issue #52) — menu items don't position
    /// themselves until macOS opens the menu, so pinning a pill to
    /// `.zero` would stack every result at the screen origin.
    case verticalList
}

@MainActor
public final class SearchMode: ModeSession {

    public let name = "search"
    // No peek key: a query may hold a space.
    public let tap: ModeKeyTap<SearchKeys>
    public let onEnd: (any ModeSession) -> Void

    private let sound: SoundPlayer?
    private let onResolve: (UIElement, HintAction) -> Void

    private let panel: NSPanel
    private let canvas: SearchCanvas

    /// `elements` are the candidates for the whole session: reading them
    /// again on each key would be slow and would change their ids.
    public init(
        elements: [UIElement],
        config: PerchConfig,
        renderMode: SearchRenderMode,
        sound: SoundPlayer?,
        onResolve: @escaping (UIElement, HintAction) -> Void,
        onEnd: @escaping (any ModeSession) -> Void
    ) {
        self.tap = ModeKeyTap(
            SearchKeys(elements: elements, synonyms: config.search.synonyms),
            cancelKey: config.hotkey.cancel)
        self.sound = sound
        self.onResolve = onResolve
        self.onEnd = onEnd
        log.line("search: \(elements.count) elements")

        let frame = OverlayCoords.unionFrame()
        let p = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [
            .canJoinAllSpaces, .stationary, .ignoresCycle,
            .fullScreenAuxiliary,
        ]
        let cv = SearchCanvas(
            frame: NSRect(origin: .zero, size: frame.size),
            config: config,
            renderMode: renderMode)
        cv.unionFrame = frame
        cv.primaryHeight = OverlayCoords.primaryHeight()
        p.contentView = cv
        self.panel = p
        self.canvas = cv
    }

    public func open() {
        let union = OverlayCoords.unionFrame()
        panel.setFrame(union, display: false)
        canvas.frame = NSRect(origin: .zero, size: union.size)
        canvas.unionFrame = union
        canvas.primaryHeight = OverlayCoords.primaryHeight()
        refresh()
        panel.orderFrontRegardless()
        sound?.playActivate()
    }

    public func close() {
        panel.orderOut(nil)
    }

    public func perform(_ action: SearchKeys.Action) {
        switch action {
        case .refresh:
            refresh()
        case .pick(let element, let action):
            sound?.playMatch()
            end()
            onResolve(element, action)
        }
    }

    private func refresh() {
        canvas.present(query: tap.vocabulary.query, matches: tap.vocabulary.matches)
    }
}

/// Minimal canvas for search mode: paints the query strip at top
/// centre + numbered pills over each AX match. Doesn't share with
/// OverlayCanvas (the hint-mode canvas) to keep the visual rules
/// for each mode isolated — search mode never needs scale-in,
/// matched-prefix glow, or miss-flash; hint mode never needs the
/// query strip.
@MainActor
private final class SearchCanvas: NSView {

    /// Same conversion fields as `OverlayCanvas`. See its docstring
    /// for the AX→canvas formula and why both `unionFrame` and
    /// `primaryHeight` are needed.
    var unionFrame: CGRect = .zero
    var primaryHeight: CGFloat = 0
    private let config: PerchConfig
    private let renderMode: SearchRenderMode
    private var query: String = ""
    private var matches: [UIElement] = []

    init(
        frame frameRect: NSRect,
        config: PerchConfig,
        renderMode: SearchRenderMode
    ) {
        self.config = config
        self.renderMode = renderMode
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func present(query: String, matches: [UIElement]) {
        self.query = query
        self.matches = matches
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Share the hint-mode palette + font + pill-shape resolution
        // so a user's `[overlay].theme = "dracula"` paints search /
        // menu / windows / emoji pills with the same identity.
        // Accent override (`[overlay].accent = "#XXXXXX"`) wins via
        // `HintPainter.resolvePalette`.
        let palette = HintPainter.resolvePalette(cfg: config)
        let accent = palette.accentColor
        let font = HintPainter.labelFont(
            palette.font, size: config.overlay.fontSize)
        let small = HintPainter.labelFont(
            palette.font, size: config.overlay.fontSize - 1)

        // 1) Query strip at top centre.
        let label = "🔍  " + (query.isEmpty ? "search…" : query)
        let attr = NSAttributedString(string: label, attributes: [
            .font: font, .foregroundColor: palette.textColor])
        let textSize = attr.size()
        let stripW = ceil(textSize.width) + 28
        let stripH = ceil(font.boundingRectForFont.height) + 18
        let stripX = (bounds.width - stripW) / 2
        let stripY: CGFloat = 24
        let stripRect = CGRect(
            x: stripX, y: stripY, width: stripW, height: stripH)
        let stripPath = NSBezierPath(
            roundedRect: stripRect, xRadius: 12, yRadius: 12)
        // Strip body uses the theme's pill bg (less opaque so the
        // user can still see what's behind), border in accent.
        NSColor(hex: palette.pillBgHex,
                min(palette.pillBgAlpha + 0.4, 1))
            .setFill()
        stripPath.fill()
        accent.withAlphaComponent(0.9).setStroke()
        stripPath.lineWidth = 2
        stripPath.stroke()
        attr.draw(at: NSPoint(
            x: stripX + 14,
            y: stripY + (stripH - textSize.height) / 2 - 1))

        // 2) Match pills — placement depends on `renderMode`.
        switch renderMode {
        case .pillsOverElements:
            drawMatchPillsOverFrames(
                font: font, small: small,
                accent: accent, textColor: palette.textColor)
        case .verticalList:
            drawMatchListBelowStrip(
                font: font, small: small,
                accent: accent, textColor: palette.textColor,
                listOriginY: stripY + stripH + 10)
        }
    }

    /// Per-match pill positioned over the match's AX frame
    /// (`overlay --search` default). Each pill is clamped into the canvas
    /// so a partially-off-screen match still renders inside.
    /// `overlay --search` targets the full app AX walk, where elements
    /// rarely carry `kAXMenuItemCmd*` attributes, so the shortcut
    /// annotation is omitted here — the menu mode's vertical list
    /// is the only renderer that surfaces shortcuts (issue #58).
    private func drawMatchPillsOverFrames(
        font: NSFont, small: NSFont,
        accent: NSColor, textColor: NSColor
    ) {
        for (i, e) in matches.enumerated() {
            let parts = pillTextParts(
                digit: i + 1, element: e,
                font: font, small: small,
                showShortcut: false, textColor: textColor)
            let tSize = parts.label.size()
            let w = ceil(tSize.width) + 20
            let h = ceil(font.boundingRectForFont.height) + 14

            let local = OverlayCoords.canvasLocal(
                cg: e.frame.origin,
                unionFrame: unionFrame,
                primaryHeight: primaryHeight)
            var x = local.x
            var y = local.y
            x = min(max(x, 6), bounds.width - w - 6)
            y = min(max(y, 6), bounds.height - h - 6)
            let r = CGRect(x: x, y: y, width: w, height: h)
            drawPill(rect: r, accent: accent)
            parts.label.draw(at: NSPoint(
                x: r.origin.x + 10,
                y: r.origin.y + (h - tSize.height) / 2 - 1))
        }
    }

    /// Vertical list of matches centred under the query strip
    /// (`overlay --menu`). All match pills share one width sized to the
    /// widest label so the column reads as a single Spotlight-style
    /// result list. Used when match frames are `.zero` (menu items
    /// have no on-screen frame).
    ///
    /// Issue #58: when at least one match has a `shortcut`, the
    /// pill width grows to accommodate a right-aligned shortcut
    /// annotation (`⌘Q`, `⇧⌘N`, …). Pills without a shortcut
    /// still align cleanly against the right-edge gutter because
    /// every pill in the column shares one width. The gutter
    /// collapses to zero when no match has a shortcut, so the
    /// idle / opt-out / fall-through cases render exactly as they
    /// did pre-#58.
    private func drawMatchListBelowStrip(
        font: NSFont, small: NSFont,
        accent: NSColor, textColor: NSColor,
        listOriginY: CGFloat
    ) {
        guard !matches.isEmpty else { return }
        let showShortcuts = config.overlay.showShortcuts
        let rendered = matches.enumerated().map { i, e in
            pillTextParts(
                digit: i + 1, element: e,
                font: font, small: small,
                showShortcut: showShortcuts,
                textColor: textColor)
        }
        let h = ceil(font.boundingRectForFont.height) + 14
        let gap: CGFloat = 6
        let maxLabelW = rendered
            .map { $0.label.size().width }.max() ?? 0
        let maxShortcutW = rendered
            .map { $0.shortcut?.size().width ?? 0 }.max() ?? 0
        // Collapse the inter-column gap when no row has a
        // shortcut so the column doesn't grow visibly wider just
        // because the feature is enabled.
        let interGap: CGFloat = maxShortcutW > 0 ? 20 : 0
        let w = ceil(maxLabelW + interGap + maxShortcutW) + 20
        let x = (bounds.width - w) / 2

        for (i, parts) in rendered.enumerated() {
            let y = listOriginY + CGFloat(i) * (h + gap)
            let r = CGRect(x: x, y: y, width: w, height: h)
            drawPill(rect: r, accent: accent)
            let labelSize = parts.label.size()
            parts.label.draw(at: NSPoint(
                x: r.origin.x + 10,
                y: r.origin.y + (h - labelSize.height) / 2 - 1))
            if let sc = parts.shortcut {
                let scSize = sc.size()
                sc.draw(at: NSPoint(
                    x: r.origin.x + w - scSize.width - 10,
                    y: r.origin.y + (h - scSize.height) / 2 - 1))
            }
        }
    }

    /// Build the (label, shortcut) attributed strings for one
    /// match. Label is the `<digit> <truncated-title>` pair every
    /// renderer needs; `shortcut` is the dimmer right-aligned
    /// annotation that `overlay --menu` surfaces. `shortcut` is `nil` when
    /// the element has no `UIElement.shortcut`, when
    /// `showShortcut` is false, OR when the caller is the
    /// pills-over-frames renderer that doesn't surface shortcuts.
    ///
    /// Truncated to 64 chars so deeply-nested menu paths
    /// (`Develop > Web Inspector > Open Inspector`) stay readable
    /// without overflowing the list column.
    private func pillTextParts(
        digit: Int, element: UIElement,
        font: NSFont, small: NSFont,
        showShortcut: Bool,
        textColor: NSColor
    ) -> (label: NSAttributedString,
          shortcut: NSAttributedString?) {
        let digitAttr = NSAttributedString(
            string: "\(digit)",
            attributes: [.font: font,
                         .foregroundColor: textColor])
        let titleAttr = NSAttributedString(
            string: " " + (element.label.isEmpty
                            ? element.role.lowercased()
                            : element.label).prefix(64).description,
            attributes: [.font: small,
                         .foregroundColor: textColor])
        let label = NSMutableAttributedString()
        label.append(digitAttr)
        label.append(titleAttr)

        var shortcut: NSAttributedString? = nil
        if showShortcut, let s = element.shortcut, !s.isEmpty {
            shortcut = NSAttributedString(
                string: s,
                attributes: [
                    .font: small,
                    .foregroundColor: textColor
                        .withAlphaComponent(0.65),
                ])
        }
        return (label, shortcut)
    }

    /// Common rounded-rect fill + hairline border used by both
    /// match renderers.
    private func drawPill(rect: CGRect, accent: NSColor) {
        let p = NSBezierPath(
            roundedRect: rect, xRadius: 10, yRadius: 10)
        accent.withAlphaComponent(0.85).setFill()
        p.fill()
        NSColor.white.withAlphaComponent(0.4).setStroke()
        p.lineWidth = 1
        p.stroke()
    }
}
