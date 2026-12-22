// Coordinate-grid mode (issue #66 / M4-α + issue #67 / M4-β).
// The explicit AX-bypass fallback: when hint mode can't see the
// target (Figma canvas, Photoshop, custom-drawn UI, web `<canvas>`),
// perch overlays a labeled grid across the screen union and warps
// the cursor to the picked cell's center via synthetic `CGEvent`.
//
// `overlay --grid` enters with `maxDepth = 1` — a single grid pass, label
// pick → click. `overlay --rgrid` (M4-β) enters with `maxDepth = config.
// gridMaxDepth` (default 3) — each label pick subdivides the
// chosen cell and re-renders a finer grid until the depth budget
// runs out. The terminal action (click) happens either at the
// final depth automatically OR earlier via `space` / `Enter` (the
// "good enough, click here" shortcut). `Backspace` pops one level
// (returns to the parent grid) so a misclick doesn't force a
// restart.
//
// CLAUDE.md previously banned synthetic mouse clicks ("AX press
// is less disruptive"). That rule was right for hint mode — every
// AX target has a meaningful `kAXPressAction`. Grid mode is the
// deliberate exception: by definition there's no AX target, so
// `CGEvent` mouse is the ONLY dispatch path. The carve-out is
// documented in CLAUDE.md → "Mouse synthesis carve-out".
//
// Architecture:
//   - `GridKeys` in Core cuts the cells (synthetic `UIElement`s with
//     role `"GridCell"`), labels them with hint mode's alphabet, and
//     decides what each key does.
//   - Renders labels at cell centers using the same accent /
//     blur / animation knobs as the hint overlay.
//   - Dispatches `CGEvent` mouse-down + mouse-up directly. No
//     trip through `UIElementSource.act(...)` — the seam is for
//     AX-anchored elements; grid is the deliberately untyped
//     fallback.
//
// Action mapping (modifier-driven, mirrors hint mode where it
// makes sense):
//   bare        →  warp + left click
//   Shift       →  warp + right click
//   Cmd         →  warp only (no click — useful before overlay --drag)
//   Cmd+Shift   →  warp + left click + re-enter grid mode
//                  (chained operations: many quick clicks)

import AppKit
import CoreGraphics
import Foundation
import PerchCore

@MainActor
public final class GridMode: ModeSession {

    public let name = "grid"
    public let tap: ModeKeyTap<GridKeys>
    public let onEnd: (any ModeSession) -> Void
    /// Enter the grid again after a Cmd+Shift click.
    private let onReenter: () -> Void

    private let panel: NSPanel
    private let canvas: OverlayCanvas
    private let sound: SoundPlayer?

    /// `maxDepth` 1 clicks the picked cell (`overlay --grid`); more divides it
    /// again up to that depth (`overlay --rgrid`), with the smaller
    /// `recursive-*` density so that a label stays one letter long.
    /// `initialFrame` is divided instead of all the screens (chord `g`).
    public init(
        config: PerchConfig,
        maxDepth: Int,
        initialFrame: CGRect? = nil,
        sound: SoundPlayer?,
        onReenter: @escaping () -> Void,
        onEnd: @escaping (any ModeSession) -> Void
    ) {
        self.sound = sound
        self.onReenter = onReenter
        self.onEnd = onEnd

        let frame = OverlayCoords.unionFrame()
        let grid = config.grid
        let (cols, rows) = maxDepth > 1
            ? (grid.recursiveCols, grid.recursiveRows)
            : (grid.cols, grid.rows)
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
        // Use the shared OverlayCanvas — grid pills sit at cell
        // centers (`.elementCenter`) and pick up every visual
        // effect (theme / appear / match / unmatch / narrow /
        // border / pill-shape / modifier-badge) that hint mode
        // uses. The only behaviour split is the dispatch path
        // (synthetic CGEvent click vs AXPress) which lives in
        // GridMode, not the canvas.
        let cv = OverlayCanvas(
            frame: NSRect(origin: .zero, size: frame.size),
            config: config,
            placement: .elementCenter)
        cv.unionFrame = frame
        cv.primaryHeight = OverlayCoords.primaryHeight()
        p.contentView = cv
        self.panel = p
        self.canvas = cv
        self.tap = ModeKeyTap(
            GridKeys(
                frame: initialFrame ?? frame, maxDepth: maxDepth,
                cols: cols, rows: rows, labels: config.labels),
            cancelKey: config.hotkey.cancel,
            peekKey: config.overlay.peekKey,
            onModifiers: { cv.setModifierFlags($0) })
        log.line("grid: \(cols)×\(rows) cells, maxDepth=\(maxDepth)")
    }

    public func open() {
        // The per-app effects do not apply: the grid belongs to no app.
        canvas.beginActivation(bundleID: nil)
        present()
        canvas.startBorderCycle()
        panel.orderFrontRegardless()
        sound?.playActivate()
    }

    public func close() {
        canvas.stopBorderCycle()
        canvas.clear()
        panel.orderOut(nil)
    }

    public func peek(_ hidden: Bool) {
        if hidden {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    public func perform(_ action: GridKeys.Action) {
        switch action {
        case .narrow:
            present()
        case .drill:
            // An empty canvas plays the `appear` effect for the new cells.
            canvas.clear()
            present()
            log.line("grid: drill to depth=\(tap.vocabulary.depth) "
                     + "frame=\(OverlayCoords.rectString(tap.vocabulary.frame))")
        case .pop:
            present()
            log.line("grid: popped to depth=\(tap.vocabulary.depth)")
        case .click(let click, let frame, let label):
            sound?.playMatch()
            dispatch(click, at: CGPoint(x: frame.midX, y: frame.midY), label: label)
            end()
            if click == .leftClickContinuous {
                // On the next turn of the run loop, after the posted click.
                DispatchQueue.main.async { [onReenter] in onReenter() }
            }
        }
    }

    private func present() {
        canvas.present(hints: tap.vocabulary.surviving, typed: tap.vocabulary.typed)
    }

    /// Synthesise the mouse events. `warpOnly` skips the click —
    /// useful for "park the cursor, then enter `overlay --drag`" workflows.
    /// For `leftClick` / `rightClick` / `leftClickContinuous` the
    /// mouseDown+mouseUp pair is posted at `cghidEventTap` so the
    /// focused window receives it without perch needing to be
    /// active.
    private func dispatch(
        _ action: GridClick, at point: CGPoint, label: String
    ) {
        // Warp the cursor first — every action paths through this.
        // `CGWarpMouseCursorPosition` doesn't generate a mouse
        // event; we synthesise the click separately so apps see a
        // clean "move + click" pair.
        let warpErr = CGWarpMouseCursorPosition(point)
        if warpErr != .success {
            log.line("grid: warp failed (\(warpErr.rawValue)) → "
                     + "(\(Int(point.x)),\(Int(point.y)))")
        }
        if action == .warpOnly {
            log.line("grid: warp-only → \(label) "
                     + "@ (\(Int(point.x)),\(Int(point.y)))")
            return
        }

        let mouseType: (down: CGEventType, up: CGEventType, button: CGMouseButton)
        switch action {
        case .leftClick, .leftClickContinuous:
            mouseType = (.leftMouseDown, .leftMouseUp, .left)
        case .rightClick:
            mouseType = (.rightMouseDown, .rightMouseUp, .right)
        case .warpOnly:
            return                              // handled above
        }
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(
                mouseEventSource: src,
                mouseType: mouseType.down,
                mouseCursorPosition: point,
                mouseButton: mouseType.button),
              let up = CGEvent(
                mouseEventSource: src,
                mouseType: mouseType.up,
                mouseCursorPosition: point,
                mouseButton: mouseType.button)
        else {
            log.line("grid: CGEvent create failed → \(label)")
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        log.line("grid: \(action) → \(label) "
                 + "@ (\(Int(point.x)),\(Int(point.y)))")
    }
}
