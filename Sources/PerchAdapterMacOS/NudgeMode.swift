// Arrow-nudge cursor mode (issue #68 / M4-γ). The last-mile
// pixel adjustment that complements `overlay --grid` / `overlay --rgrid`: after
// the grid lands the cursor close, `overlay --nudge` walks it the rest
// of the way with arrow keys + step-size modifiers.
//
// No overlay panel — the cursor is the visual feedback. `NudgeKeys`
// in Core intercepts arrows + space / Enter for the duration of the
// mode. The user "sees" the
// mode by watching the cursor move; if they want to confirm,
// `/tmp/perch.status` carries the mode name.
//
// Bindings (active while nudge mode is up):
//   ←↑↓→               1 px in that direction (precision)
//   Shift+arrow        10 px
//   Alt+arrow          100 px
//   Cmd+arrow          jump to the edge of the screen union
//                       (very large delta, macOS clamps)
//   space / Enter      left click at current cursor + exit
//   Shift+(space|Ret)  right click + exit
//   Cmd+(space|Ret)    middle click + exit
//   Esc / cancel key   exit silently (no click)
//   any other key      exit + let through (so the user isn't stuck)
//
// Modifier choice on the step: Alt (not Ctrl) for the "medium"
// step. Ctrl stays reserved for the user's own system shortcuts —
// intercepting Ctrl+arrow inside nudge would collide with Mission
// Control / Spaces bindings on macOS.
//
// Dispatch is `CGWarpMouseCursorPosition` for the move plus a
// `mouseMoved` `CGEvent` so apps under the cursor see the hover
// (tooltips, button highlight). Cursor jump is visible and
// intentional — same "AX-bypass carve-out" as `overlay --grid`.

import AppKit
import CoreGraphics
import Foundation
import PerchCore

@MainActor
public final class NudgeMode: ModeSession {

    public let name = "nudge"
    public let tap: ModeKeyTap<NudgeKeys>
    public let onEnd: (any ModeSession) -> Void

    public init(cancelKey: String, onEnd: @escaping (any ModeSession) -> Void) {
        self.tap = ModeKeyTap(NudgeKeys(), cancelKey: cancelKey)
        self.onEnd = onEnd
    }

    public func perform(_ action: NudgeKeys.Action) {
        switch action {
        case .move(let offset):
            nudge(by: offset)
        case .click(let button):
            click(button)
            end()
        }
    }

    /// Read current cursor position via `CGEvent(source:)?.location`
    /// — gives CG global coords (top-left origin, matches our other
    /// dispatch paths). `NSEvent.mouseLocation` uses NS coords
    /// (bottom-left) and would need conversion; the CG event path
    /// is one call.
    private func currentCursor() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func nudge(by offset: CGVector) {
        let from = currentCursor()
        let target = CGPoint(x: from.x + offset.dx, y: from.y + offset.dy)
        warpAndHover(target: target)
        log.line("nudge: (\(Int(from.x)),\(Int(from.y))) → "
                 + "(\(Int(target.x)),\(Int(target.y)))")
    }

    private func click(_ button: CGMouseButton) {
        let at = currentCursor()
        let kind: (down: CGEventType, up: CGEventType) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp)
        case .right: (.rightMouseDown, .rightMouseUp)
        default: (.otherMouseDown, .otherMouseUp)
        }
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(
                mouseEventSource: src,
                mouseType: kind.down,
                mouseCursorPosition: at,
                mouseButton: button),
              let up = CGEvent(
                mouseEventSource: src,
                mouseType: kind.up,
                mouseCursorPosition: at,
                mouseButton: button)
        else {
            log.line("nudge: click CGEvent create failed")
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        log.line("nudge: button \(button.rawValue) click @ "
                 + "(\(Int(at.x)),\(Int(at.y)))")
    }

    /// Warp the cursor AND post a `mouseMoved` event so apps under
    /// the cursor see the hover. Without the move event, hover-
    /// dependent UI (tooltips, button highlight) wouldn't update
    /// — the cursor would look "frozen" visually even though
    /// macOS knows it moved.
    private func warpAndHover(target: CGPoint) {
        let warpErr = CGWarpMouseCursorPosition(target)
        if warpErr != .success {
            log.line("nudge: warp failed (\(warpErr.rawValue))")
        }
        guard let src = CGEventSource(stateID: .hidSystemState),
              let move = CGEvent(
                mouseEventSource: src,
                mouseType: .mouseMoved,
                mouseCursorPosition: target,
                mouseButton: .left)
        else { return }
        move.post(tap: .cghidEventTap)
    }
}
