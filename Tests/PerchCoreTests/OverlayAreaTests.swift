import CoreGraphics
import Testing
@testable import PerchCore

/// Arrangements of two displays. The primary one is 1440×900.
struct OverlayAreaTests {

    struct Arrangement: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// The other display, in the coordinates of `NSScreen`.
        var other: CGRect?
        /// The union of both, in the coordinates of AX elements and mouse events.
        let cgFrame: CGRect

        static let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)

        var area: OverlayArea {
            OverlayArea(
                appKitFrame: other.map(Self.primary.union) ?? Self.primary,
                primaryHeight: Self.primary.height)
        }
    }

    static let arrangements = [
        Arrangement(
            testDescription: "one display",
            cgFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)),
        Arrangement(
            testDescription: "above",
            other: CGRect(x: 0, y: 900, width: 1920, height: 1080),
            cgFrame: CGRect(x: 0, y: -1080, width: 1920, height: 1980)),
        Arrangement(
            testDescription: "below",
            other: CGRect(x: 0, y: -1080, width: 1920, height: 1080),
            cgFrame: CGRect(x: 0, y: 0, width: 1920, height: 1980)),
        Arrangement(
            testDescription: "left, taller, bottom edges level",
            other: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            cgFrame: CGRect(x: -1920, y: -180, width: 3360, height: 1080)),
        Arrangement(
            testDescription: "left, shorter, top edges level",
            other: CGRect(x: -1280, y: 100, width: 1280, height: 800),
            cgFrame: CGRect(x: -1280, y: 0, width: 2720, height: 900)),
    ]

    @Test(arguments: arrangements)
    func theAreaCoversBothDisplays(_ arrangement: Arrangement) {
        #expect(arrangement.area.cgFrame == arrangement.cgFrame)
    }

    @Test(arguments: arrangements)
    func theTopLeftCornerOfTheAreaIsTheOriginOfItsView(_ arrangement: Arrangement) {
        let area = arrangement.area
        #expect(area.local(arrangement.cgFrame.origin) == .zero)
        // The primary display starts at the CG origin.
        #expect(area.local(.zero)
            == CGPoint(x: -arrangement.cgFrame.minX, y: -arrangement.cgFrame.minY))
    }

    @Test func onOneDisplayAPointStaysWhereItIs() {
        let point = CGPoint(x: 300, y: 40)
        #expect(Self.arrangements[0].area.local(point) == point)
    }

    /// The pills are drawn at `local` of the cells, and a click goes to the
    /// cells as they are, so both are right only if the cells fill the area.
    /// 1440, 1920 and 2720 do not divide by 7, nor 900, 1080 and 1980 by 11.
    @Test(arguments: arrangements)
    func theGridFillsTheViewToItsLastCell(_ arrangement: Arrangement) throws {
        let area = arrangement.area
        let cells = GridKeys.cells(of: area.cgFrame, cols: 7, rows: 11).map(\.frame)
        let first = try #require(cells.first)
        let last = try #require(cells.last)
        #expect(area.local(first.origin) == .zero)
        let end = area.local(CGPoint(x: last.maxX, y: last.maxY))
        #expect(abs(end.x - area.appKitFrame.width) < 1e-9)
        #expect(abs(end.y - area.appKitFrame.height) < 1e-9)
        // No gap between two neighbours.
        #expect(abs(cells[0].maxX - cells[1].minX) < 1e-9)
        #expect(abs(cells[0].maxY - cells[7].minY) < 1e-9)
    }
}
