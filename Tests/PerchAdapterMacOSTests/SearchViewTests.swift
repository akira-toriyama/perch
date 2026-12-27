import AppKit
import PerchCore
import TestSupport
import Testing

@testable import PerchAdapterMacOS

/// Where the search modes draw, and in which colour: `docs/capabilities.md` §5.
@MainActor
struct SearchViewTests {
    /// A search mode on a display of 400 × 300 pt, above and left of the primary one.
    @MainActor private struct Picture {
        static let display = OverlayArea(
            appKitFrame: CGRect(x: -400, y: 900, width: 400, height: 300), primaryHeight: 900)
        let raster: Raster
        private var scale: CGFloat { CGFloat(raster.w) / 400 }

        init(_ matches: [UIElement], _ mode: SearchRenderMode, _ overlay: String = "") {
            let config = decoded("""
                [overlay]
                theme = "plain"
                \(overlay)
                [overlay.themes.plain]
                pill-bg = "#0000ff"
                pill-bg-alpha = 0.3
                accent = "#ff0000"
                text = "#00ff00"
                """)
            raster = rasterizeHosted(
                SearchView(
                    look: SearchLook(config.overlay), query: "", matches: matches,
                    renderMode: mode, display: Self.display),
                width: 400, height: 300)
        }

        // The colours are pure in sRGB. The profile of the screen moves them a little.

        /// The rectangle, in points, around the pixels of `rows` that `isPart` takes.
        private func box(_ rows: Range<CGFloat>, _ isPart: (RGBA) -> Bool) -> CGRect {
            var box = CGRect.null
            for y in Int(rows.lowerBound * scale)..<Int(rows.upperBound * scale) {
                for x in 0..<raster.w where isPart(raster.at(x, y)) {
                    box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            return box.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        }

        /// The fill of the pills: the accent at 85%. By default below the query,
        /// whose border has the accent too.
        func pills(_ rows: Range<CGFloat> = 70..<300) -> CGRect {
            box(rows) { $0.r > 0.9 && $0.g < 0.3 && abs($0.a - 0.85) < 0.02 }
        }
        /// The fill of the query: the background at 0.3 + 0.4.
        var query: CGRect { box(0..<300) { $0.b > 0.9 && abs($0.a - 0.7) < 0.02 } }
        /// Without the border of the pills, which is white over the accent.
        func text(_ rows: Range<CGFloat>) -> CGRect { box(rows) { $0.g > 0.4 && $0.r < 0.7 } }
        /// Without the shortcuts, which are at 65%.
        func fullText(_ rows: Range<CGFloat>) -> CGRect { box(rows) { $0.g > 0.95 && $0.r < 0.5 } }
    }

    private func element(
        _ label: String, at corner: CGPoint = .zero, shortcut: String? = nil
    ) -> UIElement {
        UIElement(
            id: label, role: "MenuItem", label: label,
            frame: CGRect(origin: corner, size: CGSize(width: 40, height: 20)), shortcut: shortcut)
    }

    /// The display spans -400…0 by -300…0 in the coordinates of the elements.
    @Test func aPillIsOnTheCornerOfItsElement() {
        let pills = Picture([element("Save", at: CGPoint(x: -300, y: -180))], .pillsOverElements).pills()
        #expect(abs(pills.minX - 100) <= 1 && abs(pills.minY - 120) <= 1, "\(pills)")
    }

    @Test func aPillStaysInsideTheDisplay() {
        func pills(_ x: CGFloat, _ y: CGFloat, _ rows: Range<CGFloat>) -> CGRect {
            Picture([element("Save", at: CGPoint(x: x, y: y))], .pillsOverElements).pills(rows)
        }
        let topLeft = pills(-430, -310, 0..<20), bottomRight = pills(-5, -4, 70..<300)
        #expect(abs(topLeft.minX - 6) <= 1 && abs(topLeft.minY - 6) <= 1, "\(topLeft)")
        #expect(abs(bottomRight.maxX - 394) <= 1 && abs(bottomRight.maxY - 294) <= 1, "\(bottomRight)")
    }

    /// Also over a list that is longer than the display.
    @Test(arguments: [0, 1, 9])
    func theQueryIsAtTheTopOfTheDisplay(_ count: Int) {
        let query = Picture((0..<count).map { element("\($0)") }, .verticalList).query
        #expect(abs(query.minY - 25) <= 1 && abs(query.midX - 200) <= 1, "\(query)")
    }

    /// The first row has the longest title and the second one the longest shortcut.
    @Test func theShortcutsEndAtOneEdge() {
        let items = [element("Enter Full Screen", shortcut: "X"), element("Quit", shortcut: "⌃⌥⇧⌘X")]
        let picture = Picture(items, .verticalList)
        let first = 80..<105 as Range<CGFloat>, second = 125..<150 as Range<CGFloat>
        let pills = [picture.pills(first), picture.pills(second)]
        #expect(pills[0].width > 200 && pills[0].minX == pills[1].minX && pills[0].maxX == pills[1].maxX, "\(pills)")
        let text = [picture.text(first), picture.text(second)]
        #expect(abs(text[0].maxX - text[1].maxX) <= 1 && text[1].maxX > pills[1].maxX - 13, "\(text)")
        #expect(picture.fullText(second).maxX < 200, "the shortcut is paler than the title")

        let without = Picture(items, .verticalList, "shortcut-badge = false")
        #expect(without.pills(first).width < pills[0].width - 20)
    }

    @Test func aLongTitleIsCut() {
        #expect(SearchView.title(of: element(String(repeating: "a", count: 65))).count == 64)
        #expect(SearchView.title(of: element("")) == "menuitem")
    }
}
