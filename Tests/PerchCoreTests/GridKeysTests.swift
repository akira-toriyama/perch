import CoreGraphics
import Testing
@testable import PerchCore

struct GridKeysTests {

    private static let screen = CGRect(x: -100, y: 50, width: 400, height: 200)

    private func keys(maxDepth: Int = 1, cols: Int = 2, rows: Int = 2, alphabet: String = "asdf") -> GridKeys {
        GridKeys(
            frame: Self.screen, maxDepth: maxDepth, cols: cols, rows: rows,
            labels: LabelsConfig(alphabet: alphabet, prioritiseCenter: false))
    }

    @Test func theCellsCoverTheFrameRowByRow() {
        let keys = keys()
        #expect(keys.hints.map(\.keys) == ["a", "s", "d", "f"])
        #expect(keys.hints.map(\.element.id) == ["grid:0:0", "grid:0:1", "grid:1:0", "grid:1:1"])
        #expect(keys.hints.map(\.element.frame) == [
            CGRect(x: -100, y: 50, width: 200, height: 100),
            CGRect(x: 100, y: 50, width: 200, height: 100),
            CGRect(x: -100, y: 150, width: 200, height: 100),
            CGRect(x: 100, y: 150, width: 200, height: 100),
        ])
        #expect(GridKeys.cells(of: Self.screen, cols: 0, rows: 3).isEmpty)
    }

    /// Option turns the label's letter into another character on a US layout,
    /// and it selects no click of its own.
    @Test(arguments: [
        ([], .leftClick),
        (.maskShift, .rightClick),
        (.maskCommand, .warpOnly),
        ([.maskCommand, .maskShift], .leftClickContinuous),
        (.maskAlternate, .leftClick),
    ] as [(CGEventFlags, GridClick)])
    func aLabelClicksItsCell(_ flags: CGEventFlags, _ want: GridClick) {
        var label = keys()
        let cell = label.hints[1].element.frame
        #expect(label.press(.us("s", flags)) == .perform(.click(want, frame: cell, label: "s")))
        var center = keys()
        for code in [KeyCode.returnKey, KeyCode.keypadEnter] {
            #expect(center.press(.code(code, flags))
                == .perform(.click(want, frame: Self.screen, label: "center@depth=1")))
        }
    }

    /// Otherwise a held letter picks one cell after the other down to the last
    /// level, and a held Backspace leaves all the levels.
    @Test func aHeldKeyIsPressedOnce() {
        var keys = keys(maxDepth: 3)
        #expect(keys.press(.us("a")) == .perform(.drill))
        #expect(keys.press(.us("a").again) == .swallow)
        #expect(keys.press(.us("s")) == .perform(.drill))
        #expect(keys.press(.code(KeyCode.backspace)) == .perform(.pop))
        #expect(keys.press(.code(KeyCode.backspace).again) == .swallow)
        #expect(keys.depth == 2)
    }

    @Test func aLongLabelNarrowsUntilOneCellIsLeft() {
        // 4 letters for 9 cells: a, s, then d- and f- prefixes.
        var keys = keys(cols: 3, rows: 3)
        #expect(keys.press(.us("d")) == .perform(.narrow))
        #expect(keys.surviving.map(\.keys) == ["da", "ds", "dd", "df"])
        #expect(keys.press(.code(KeyCode.backspace)) == .perform(.narrow))
        #expect(keys.typed.isEmpty)
        #expect(keys.press(.code(KeyCode.backspace)) == .swallow)
        keys.type("d")
        let cell = keys.surviving[1].element.frame
        #expect(keys.press(.us("s")) == .perform(.click(.leftClick, frame: cell, label: "ds")))
    }

    @Test func aLabelDrillsUntilTheLastLevelAndBackspaceGoesUp() {
        var keys = keys(maxDepth: 3)
        #expect(keys.depth == 1)
        // The modifiers count on the key that clicks, and this one drills.
        #expect(keys.press(.us("f", .maskShift)) == .perform(.drill))
        #expect(keys.depth == 2)
        #expect(keys.frame == CGRect(x: 100, y: 150, width: 200, height: 100))
        #expect(keys.typed.isEmpty)
        #expect(keys.type("a") == .perform(.drill))
        #expect(keys.depth == 3)
        #expect(keys.press(.code(KeyCode.backspace)) == .perform(.pop))
        #expect(keys.depth == 2)
        #expect(keys.frame == CGRect(x: 100, y: 150, width: 200, height: 100))
        #expect(keys.press(.code(KeyCode.returnKey))
            == .perform(.click(.leftClick, frame: keys.frame, label: "center@depth=2")))
        keys.type("a")
        let cell = keys.hints[0].element.frame
        #expect(cell == CGRect(x: 100, y: 150, width: 50, height: 25))
        #expect(keys.type("a") == .perform(.click(.leftClick, frame: cell, label: "a")))
    }

    /// The first letter of the alphabet goes to the middle cell of every level,
    /// wherever on the desktop that level lies.
    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 1440, height: 900),
        CGRect(x: -1920, y: -180, width: 3360, height: 1080),
        CGRect(x: 700, y: 600, width: 300, height: 90),
    ])
    func theMiddleCellGetsTheFirstLetter(_ frame: CGRect) throws {
        var keys = GridKeys(
            frame: frame, maxDepth: 3, cols: 3, rows: 3,
            labels: LabelsConfig(alphabet: "asdfghjkl", prioritiseCenter: true))
        func middle() -> String? { keys.hints.first { $0.element.id == "grid:1:1" }?.keys }
        #expect(middle() == "a")
        let corner = try #require(keys.hints.last)
        #expect(corner.element.id == "grid:2:2")
        #expect(keys.type(corner.keys) == .perform(.drill))
        #expect(middle() == "a")
    }

    @Test func aLetterOfNoLabelQuitsAndAnyOtherKeyLeaves() {
        var letter = keys()
        #expect(letter.press(.us("x")) == .quit)
        for key in [.us("5"), .code(KeyCode.left)] as [KeyPress] {
            var keys = keys()
            #expect(keys.press(key) == .leave)
        }
    }
}
