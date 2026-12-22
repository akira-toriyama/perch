import CoreGraphics
import Testing
@testable import PerchCore

struct ElementFilterTests {

    // MARK: insideWindow

    private static let window = CGRect(x: 100, y: 50, width: 400, height: 300)

    @Test func theCentreDecides() {
        // Most of the frame is outside, and its centre is inside.
        #expect(ElementFilter.insideWindow(
            CGRect(x: -290, y: 100, width: 800, height: 20), window: Self.window))
        // The frame reaches into the window, and its centre does not.
        #expect(!ElementFilter.insideWindow(
            CGRect(x: 480, y: 100, width: 60, height: 20), window: Self.window))
        #expect(!ElementFilter.insideWindow(
            CGRect(x: 200, y: 340, width: 60, height: 40), window: Self.window))
    }

    /// Two windows side by side do not both own the line between them.
    @Test func theFarEdgesAreOutside() {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 0, height: 0) }
        #expect(ElementFilter.insideWindow(at(100, 50), window: Self.window))
        #expect(!ElementFilter.insideWindow(at(500, 50), window: Self.window))
        #expect(!ElementFilter.insideWindow(at(100, 350), window: Self.window))
    }

    /// `.null` is what the intersection with the visible screen gives for a
    /// window that is wholly outside it.
    @Test(arguments: [
        CGRect.zero, .null,
        CGRect(x: 100, y: 50, width: 0, height: 300),
        CGRect(x: 100, y: 50, width: 400, height: 0),
    ])
    func aWindowWithoutAnAreaFiltersNothing(_ window: CGRect) {
        #expect(ElementFilter.insideWindow(
            CGRect(x: 9000, y: 9000, width: 10, height: 10), window: window))
    }

    // MARK: dedupNearOverlaps

    private func ids(_ corners: [(CGFloat, CGFloat)]) -> [String] {
        ElementFilter.dedupNearOverlaps(corners.enumerated().map { index, corner in
            UIElement(id: "\(index)", role: "Button", label: "",
                      frame: CGRect(x: corner.0, y: corner.1, width: 40, height: 20))
        }).map(\.id)
    }

    @Test func theFirstOfAStackStays() {
        #expect(ids([(10, 10), (12, 11), (10, 10), (200, 10)]) == ["0", "3"])
    }

    @Test func bothAxesMustBeClose() {
        #expect(ids([(10, 10), (10, 100), (100, 10)]) == ["0", "1", "2"])
    }

    @Test func theLimitItselfIsFarEnough() {
        let limit = ElementFilter.proximity
        #expect(ids([(0, 0), (limit, 0), (0, limit)]) == ["0", "1", "2"])
        #expect(ids([(0, 0), (limit - 0.5, 0), (0, 0.5 - limit)]) == ["0"])
    }

    /// 1 is too close to 0, and 2 to 1 alone. A dropped element drops nothing.
    @Test func onlyKeptElementsCount() {
        #expect(ids([(0, 0), (6, 0), (12, 0)]) == ["0", "2"])
    }

    @Test func theSizeDoesNotCount() {
        let kept = ElementFilter.dedupNearOverlaps([
            UIElement(id: "group", role: "Group", label: "",
                      frame: CGRect(x: 0, y: 0, width: 900, height: 600)),
            UIElement(id: "button", role: "Button", label: "",
                      frame: CGRect(x: 2, y: 2, width: 20, height: 20)),
        ])
        #expect(kept.map(\.id) == ["group"])
    }
}
