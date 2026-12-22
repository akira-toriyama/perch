// Keyboard-driven scrolling. Once entered (via `perch overlay --scroll`),
// `ScrollKeys` in Core intercepts a small set of vim-style
// keys, and this class synthesises the corresponding `CGEvent` scroll-wheel
// events. macOS gives them to the window under the pointer, as it does with
// a real wheel, whichever window has the focus. perch stays headless /
// non-active throughout.
//
// To reach the focused window instead, the pointer would have to move. An
// event with a `location` in that window scrolls it and takes the pointer
// there, and `postToPid` scrolls nothing (TextEdit, Safari and Finder on
// macOS 26.5, 2026-12-22).
//
// Bindings:
//   j        scroll DOWN  by one notch (≈ 50 px)
//   k        scroll UP    by one notch
//   d / Ctrl+d   scroll DOWN  by half a screen
//   u / Ctrl+u   scroll UP    by half a screen
//   Ctrl+f   scroll DOWN  by a full screen
//   Ctrl+b   scroll UP    by a full screen
//   gg       scroll to top (g pressed twice in succession)
//   G        scroll to bottom (Shift+g)
//   <digits> prefix-multiplier for the next motion ("5j" → 5 notches)
//   esc      exit scroll mode
//   any other key → exit scroll mode and let the key through
//
// Count buffer (issue #56):
//   Digits before a motion key buffer up and multiply the motion.
//   `12j` scrolls 12 notches; the count is consumed on motion fire
//   and cleared on Esc / unrecognised key. A bare leading `0` is
//   NOT a count (vim convention) — `0` with an empty buffer exits
//   the mode like any other unmapped key. The count is capped at
//   200 so a typo (`999999j`) can't pin the daemon spinning.
//
// `gg` / `G` go top / bottom by sending many large scroll deltas
// because there's no AX "scroll to extreme" verb that works
// reliably across native apps; the wheel event is the lowest
// common denominator. Counts ARE consumed on `gg` / `G` (so a
// stray prefix doesn't carry over) but don't multiply — there's
// no useful "go to top 5 times".
//
// Ctrl+d / Ctrl+u / Ctrl+f / Ctrl+b are the vim canonical
// bindings; the plain-letter `d` / `u` are kept as aliases
// (no breaking change for muscle-memory users). Other
// `Ctrl+<letter>` combos exit the mode and pass through, so
// system shortcuts (Ctrl+C, Ctrl+A, Ctrl+T in the terminal)
// keep working.

import ApplicationServices
import AppKit
import CoreGraphics
import Foundation
import PerchCore

@MainActor
public final class ScrollMode: ModeSession {

    public let name = "scroll"
    public let tap: ModeKeyTap<ScrollKeys>
    public let onEnd: (any ModeSession) -> Void

    private static let notch: Int32 = 50

    public init(cancelKey: String, onEnd: @escaping (any ModeSession) -> Void) {
        self.tap = ModeKeyTap(ScrollKeys(), cancelKey: cancelKey)
        self.onEnd = onEnd
    }

    public func perform(_ action: ScrollKeys.Action) {
        guard case .scroll(let motion, let count) = action else { return }
        log.line("scroll: count=\(count) \(motion)")
        let n = Int32(count)
        switch motion {
        case .notchDown: scroll(by: -Self.notch * n)
        case .notchUp: scroll(by: Self.notch * n)
        case .halfDown: scroll(by: -Self.screenHeight() / 2 * n)
        case .halfUp: scroll(by: Self.screenHeight() / 2 * n)
        case .pageDown: scroll(by: -Self.screenHeight() * n)
        case .pageUp: scroll(by: Self.screenHeight() * n)
        case .top: jump(toTop: true)
        case .bottom: jump(toTop: false)
        }
    }

    /// Synthesise a wheel scroll event in pixel units. `delta > 0`
    /// scrolls visually upward (page content moves down) — same
    /// convention as `CGEventCreateScrollWheelEvent`.
    private func scroll(by delta: Int32) {
        guard let evt = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: delta, wheel2: 0, wheel3: 0)
        else {
            log.line("scroll: CGEvent create failed")
            return
        }
        evt.post(tap: .cgSessionEventTap)
    }

    /// `gg` / `G` — fire several large notches to walk all the way
    /// to the edge. macOS scroll views clamp at the bounds, so
    /// over-shooting is safe and avoids needing per-app AX glue.
    private func jump(toTop: Bool) {
        let dir: Int32 = toTop ? 1 : -1
        for _ in 0..<20 {
            scroll(by: dir * 4000)
        }
    }

    /// 800 when no screen is reachable, as in a headless test run.
    private static func screenHeight() -> Int32 {
        Int32(NSScreen.main?.frame.height ?? 800)
    }
}
