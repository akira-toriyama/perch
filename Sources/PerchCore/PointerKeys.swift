import CoreGraphics

/// The arrow keys of nudge and drag mode, which move the pointer alike.
enum PointerStep {
    /// How far the key moves the pointer, in points with y down, or nil when
    /// it is no arrow. Cmd overshoots every screen, and macOS stops the
    /// pointer at the edge.
    static func offset(for key: KeyPress) -> CGVector? {
        let step: CGFloat = if key.holds(.maskCommand) { 10_000 }
            else if key.holds(.maskAlternate) { 100 }
            else if key.holds(.maskShift) { 10 }
            else { 1 }
        return switch key.code {
        case KeyCode.left: CGVector(dx: -step, dy: 0)
        case KeyCode.right: CGVector(dx: step, dy: 0)
        case KeyCode.up: CGVector(dx: 0, dy: -step)
        case KeyCode.down: CGVector(dx: 0, dy: step)
        default: nil
        }
    }
}

/// The keys of nudge mode: move the pointer, then click and leave.
public struct NudgeKeys: KeyVocabulary {
    public enum Action: Sendable, Equatable {
        case move(CGVector)
        case click(CGMouseButton)
    }

    public init() {}

    public mutating func press(_ key: KeyPress) -> KeyReply<Action> {
        if let offset = PointerStep.offset(for: key) { return .perform(.move(offset)) }
        guard key.code == KeyCode.space || KeyCode.isReturn(key.code) else { return .leave }
        let button: CGMouseButton = if key.holds(.maskCommand) { .center }
            else if key.holds(.maskShift) { .right }
            else { .left }
        return .perform(.click(button))
    }
}

/// The keys of drag mode: move the pointer, press the button down, move it
/// again, release.
public struct DragKeys: KeyVocabulary {
    public enum Action: Sendable, Equatable {
        case move(CGVector)
        case grab
        case drop
    }

    /// The mouse button is down. Whoever ends the mode while this is true
    /// must release it.
    public private(set) var isHolding = false

    public init() {}

    public mutating func press(_ key: KeyPress) -> KeyReply<Action> {
        if let offset = PointerStep.offset(for: key) { return .perform(.move(offset)) }
        guard key.bare.first == "d" || key.code == KeyCode.space || KeyCode.isReturn(key.code)
        else { return .leave }
        isHolding.toggle()
        return .perform(isHolding ? .grab : .drop)
    }
}
