import CoreGraphics
import ScreenCoords

/// The part of the desktop that an overlay covers, in both of the coordinate
/// systems macOS uses. Its two frames are equal only for some arrangements of
/// the displays, so code that mixes them up looks right on a single display.
public struct OverlayArea: Sendable, Equatable {
    /// In AppKit coordinates (`NSScreen`, `NSWindow`): the frame of the panel.
    public let appKitFrame: CGRect
    /// In CG coordinates (AX elements, mouse events): the frame to divide into
    /// grid cells.
    public let cgFrame: CGRect

    /// `primaryHeight` is the height of the display at the AppKit origin.
    public init(appKitFrame: CGRect, primaryHeight: CGFloat) {
        self.appKitFrame = appKitFrame
        cgFrame = cgRect(fromAppKit: appKitFrame, primaryHeight: primaryHeight)
    }

    /// Where a CG point lies in the view that fills the panel. The view is
    /// flipped: its origin is its top-left corner.
    public func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - cgFrame.minX, y: point.y - cgFrame.minY)
    }
}
