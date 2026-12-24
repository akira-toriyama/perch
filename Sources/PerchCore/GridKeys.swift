import CoreGraphics

/// What a grid pick does at the centre of the cell. Its own type, because a
/// cell is no AX element and none of `HintAction` applies to it.
public enum GridClick: Sendable, Equatable {
    case leftClick
    case rightClick
    case warpOnly
    /// Click, then enter the grid again.
    case leftClickContinuous

    public init(flags: CGEventFlags) {
        if flags.isSuperset(of: [.maskCommand, .maskShift]) {
            self = .leftClickContinuous
        } else if flags.contains(.maskCommand) {
            self = .warpOnly
        } else if flags.contains(.maskShift) {
            self = .rightClick
        } else {
            self = .leftClick
        }
    }
}

/// The keys of the grid modes: a label picks a cell, which is divided again
/// until `maxDepth` and then clicked.
public struct GridKeys: KeyVocabulary {
    public enum Action: Sendable, Equatable {
        /// `surviving` or `typed` changed.
        case narrow
        /// `frame`, `depth` and `hints` are those of the picked cell.
        case drill
        /// They are those of the level above again.
        case pop
        case click(GridClick, frame: CGRect, label: String)
    }

    private let maxDepth: Int
    private let cols: Int
    private let rows: Int
    private let labels: LabelsConfig
    /// The frames above the current one, the outermost first.
    private var parents: [CGRect] = []
    /// The rectangle that the current level divides.
    public private(set) var frame: CGRect
    public private(set) var hints: [Hint] = []
    public private(set) var typed = ""

    public init(frame: CGRect, maxDepth: Int, cols: Int, rows: Int, labels: LabelsConfig) {
        self.frame = frame
        self.maxDepth = maxDepth
        self.cols = cols
        self.rows = rows
        self.labels = labels
        label()
    }

    /// 1 at the outermost level.
    public var depth: Int { parents.count + 1 }
    public var surviving: [Hint] { Labeler.filter(hints: hints, prefix: typed) }

    public mutating func press(_ key: KeyPress) -> KeyReply<Action> {
        // A held letter does not pick a cell at every level.
        guard !key.isRepeat else { return .swallow }
        if KeyCode.isReturn(key.code) {
            return .perform(.click(
                GridClick(flags: key.flags), frame: frame, label: "center@depth=\(depth)"))
        }
        if key.code == KeyCode.backspace {
            if let parent = parents.popLast() {
                frame = parent
                label()
                return .perform(.pop)
            }
            guard typed.popLast() != nil else { return .swallow }
            return .perform(.narrow)
        }
        guard let letter = key.bare.first, letter.isLetter else { return .leave }
        typed.append(letter)
        let left = surviving
        // No flash: the grid covers every screen.
        if left.isEmpty { return .quit }
        guard let picked = left.count == 1 ? left[0] : Labeler.resolve(hints: hints, keys: typed)
        else { return .perform(.narrow) }
        guard depth < maxDepth else {
            return .perform(.click(
                GridClick(flags: key.flags), frame: picked.element.frame, label: picked.keys))
        }
        parents.append(frame)
        frame = picked.element.frame
        label()
        return .perform(.drill)
    }

    private mutating func label() {
        typed = ""
        hints = Labeler.assign(
            elements: Self.cells(of: frame, cols: cols, rows: rows),
            alphabet: labels.alphabet,
            prioritiseCenter: labels.prioritiseCenter,
            area: frame)
    }

    /// `cols` × `rows` cells of `frame`, row by row. The id marks a cell; it
    /// is no key into the adapter's table of AX elements.
    static func cells(of frame: CGRect, cols: Int, rows: Int) -> [UIElement] {
        guard cols > 0, rows > 0 else { return [] }
        let size = CGSize(width: frame.width / CGFloat(cols), height: frame.height / CGFloat(rows))
        return (0..<rows).flatMap { r in
            (0..<cols).map { c in
                UIElement(
                    id: "grid:\(r):\(c)", role: "GridCell", label: "",
                    frame: CGRect(
                        origin: CGPoint(
                            x: frame.minX + CGFloat(c) * size.width,
                            y: frame.minY + CGFloat(r) * size.height),
                        size: size))
            }
        }
    }
}
