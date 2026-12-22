// What the overlays and the AX walk need to know about the displays. This file
// reads `NSScreen`; the conversion between AppKit coordinates (y up from the
// bottom-left corner of the primary display) and CG coordinates (y down from
// its top-left corner) is sill's ScreenCoords.

import AppKit
import CoreGraphics
import PerchCore
import ScreenCoords

public enum OverlayCoords {

    /// The union of all displays, for a panel. `NSScreen.main` alone would leave
    /// no pixels for the pill of a window on another display. Read it each time
    /// a panel is shown, because displays come and go.
    static func area() -> OverlayArea {
        OverlayArea(appKitFrame: unionFrame(), primaryHeight: primaryHeight())
    }

    /// The CG frame of the display that has the focused window.
    public static func focusedDisplayFrame() -> CGRect? {
        NSScreen.main.map { cgRect(fromAppKit: $0.frame, primaryHeight: primaryHeight()) }
    }

    /// The same without the menu bar and a Dock that is not hidden.
    static func focusedVisibleFrame() -> CGRect? {
        NSScreen.main.map { cgRect(fromAppKit: $0.visibleFrame, primaryHeight: primaryHeight()) }
    }

    static func unionFrame() -> CGRect {
        let screens = NSScreen.screens
        guard var u = screens.first?.frame else {
            return NSScreen.main?.frame ?? .zero
        }
        for s in screens.dropFirst() { u = u.union(s.frame) }
        return u
    }

    /// The display at the AppKit origin, which both coordinate systems hang off.
    /// `NSScreen.main` is another one while the focused window is elsewhere.
    static func primaryScreen() -> NSScreen? {
        NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.main
    }

    static func primaryHeight() -> CGFloat {
        primaryScreen()?.frame.height ?? 0
    }

    /// Compact `(x,y W×H)` formatter for the diagnostic log so
    /// `ax: bounds cg=… ax=… → filter=…` lines stay one line and
    /// grep-friendly. Used by `AXSource` + the overlay show()
    /// path; keep the format stable so log parsers don't break.
    static func rectString(_ r: CGRect) -> String {
        if r.isNull { return "null" }
        return "(\(Int(r.minX)),\(Int(r.minY)) "
            + "\(Int(r.width))×\(Int(r.height)))"
    }
}
