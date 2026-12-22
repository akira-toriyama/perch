import CoreGraphics

/// Stages 4 and 5 of the AX filter chain (docs/architecture.md), which look only
/// at frames. All of them are in CG coordinates.
public enum ElementFilter {
    /// Two elements whose top-left corners are closer than this on both axes
    /// are one visible target. AX trees of web shells (Cursor, VS Code, Slack)
    /// stack 3 to 5 nodes at one place; toolbar buttons next to each other are
    /// 20 pt or more apart.
    public static let proximity: CGFloat = 8

    /// True when the centre of `frame` is in `window`. An intersection is not
    /// enough: it keeps the scroll tail and the hidden modals that dangle off
    /// the window.
    ///
    /// A `window` without an area means that its frame could not be read. Every
    /// element passes then, because a pill too many is better than no pills.
    public static func insideWindow(_ frame: CGRect, window: CGRect) -> Bool {
        guard window.width > 0, window.height > 0 else { return true }
        return window.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    /// `elements` without those within `proximity` of one that is already kept.
    /// The walk is depth-first, so the outermost node of a stack stays. Any
    /// node of the stack would do: they fire the same AX action.
    public static func dedupNearOverlaps(_ elements: [UIElement]) -> [UIElement] {
        var kept: [UIElement] = []
        kept.reserveCapacity(elements.count)
        for element in elements {
            let corner = element.frame.origin
            let collides = kept.contains { other in
                abs(other.frame.origin.x - corner.x) < proximity
                    && abs(other.frame.origin.y - corner.y) < proximity
            }
            if !collides { kept.append(element) }
        }
        return kept
    }
}
