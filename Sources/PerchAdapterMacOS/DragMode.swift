// Keyboard-driven drag-and-drop (issue #69 / M4-δ). Vimac /
// Homerow / Shortcat don't handle drag well because there's no
// single AX target representing the operation. Drag mode fills
// the gap with a 2-phase state machine (`DragKeys` in Core) on top
// of nudge-style cursor movement.
//
// State machine:
//
//   .positioning ── arrows → cursor move (nudge-style)
//                 \
//                  d → mouseDown at current cursor
//                       │
//                       ▼
//                    .dragging ── arrows → cursor move + mouseDragged
//                              \
//                               d / space / Enter → mouseUp + exit
//                               Esc → mouseUp (safety) + exit
//
// Step sizes during cursor movement mirror `overlay --nudge`: bare 1 px,
// Shift 10 px, Alt 100 px, Cmd screen-edge. The arrow / modifier
// vocabulary is identical to nudge mode by design — once you
// know nudge, you know drag positioning.
//
// **Esc is a safety release, NOT a cancel.** If the user is in
// `.dragging` state and presses Esc, perch fires `leftMouseUp`
// at the current cursor BEFORE tearing down — leaving an
// unmatched `mouseDown` in the system input queue is dangerous
// (the next click would behave as if "shift held" against an
// already-selected range, etc.). The drop happens wherever the
// cursor was; the user can undo if that wasn't what they wanted.
//
// Visual feedback: none for v1. The cursor's mouse-down state
// IS the feedback — apps highlight drag-over targets, the
// cursor often changes shape (closed hand, no-entry sign, etc.).
// Future follow-up: a small panel banner ("DRAG IN PROGRESS")
// once usage signals that the cursor change alone isn't enough.

import AppKit
import CoreGraphics
import Foundation
import PerchCore

@MainActor
public final class DragMode: ModeSession {

    public let name = "drag"
    public let tap: ModeKeyTap<DragKeys>
    public let onEnd: (any ModeSession) -> Void

    public init(cancelKey: String, onEnd: @escaping (any ModeSession) -> Void) {
        self.tap = ModeKeyTap(
            DragKeys(), cancelKey: cancelKey, source: KeyTap(answersLater: true))
        self.onEnd = onEnd
    }

    public func perform(_ action: DragKeys.Action) {
        switch action {
        case .move(let offset):
            move(by: offset)
        case .grab:
            post(.leftMouseDown, at: currentCursor())
        case .drop:
            post(.leftMouseUp, at: currentCursor())
            end()
        }
    }

    /// Every way out of the mode ends here, so the button never stays down.
    public func close() {
        if tap.vocabulary.isHolding {
            post(.leftMouseUp, at: currentCursor())
        }
    }

    /// While the button is down the app gets a drag event, so that it updates
    /// what it shows under the pointer.
    private func move(by offset: CGVector) {
        let from = currentCursor()
        let target = CGPoint(x: from.x + offset.dx, y: from.y + offset.dy)
        _ = CGWarpMouseCursorPosition(target)
        post(tap.vocabulary.isHolding ? .leftMouseDragged : .mouseMoved, at: target)
    }

    private func post(_ type: CGEventType, at point: CGPoint) {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(
                mouseEventSource: src, mouseType: type,
                mouseCursorPosition: point, mouseButton: .left)
        else {
            log.line("drag: CGEvent create failed (type \(type.rawValue))")
            return
        }
        event.post(tap: .cghidEventTap)
        let place = "(\(Int(point.x)),\(Int(point.y)))"
        switch type {
        case .leftMouseDown: log.line("drag: grabbed at \(place)")
        case .leftMouseUp: log.line("drag: released at \(place)")
        default: log.debug("drag: moved to \(place)")
        }
    }

    private func currentCursor() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
}
