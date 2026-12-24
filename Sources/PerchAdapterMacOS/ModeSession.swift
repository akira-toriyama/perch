import PerchCore

/// One activation of a mode: it holds the keyboard from `start()` until it
/// ends, and is not started again. `CurrentMode` keeps at most one.
@MainActor
public protocol ModeSession: AnyObject {
    associatedtype Keys: KeyVocabulary

    /// The prefix of the mode's log lines.
    var name: String { get }
    var tap: ModeKeyTap<Keys> { get }
    /// Called once when the mode ends by itself: by a key, by the end of its
    /// last effect, or because the tap could not be installed. `stop()` does
    /// not call it.
    var onEnd: (any ModeSession) -> Void { get }
    /// Whether the mode is still there only for its last effect, or for the
    /// next mode to come. Its own verb then starts it anew.
    var isOver: Bool { get }
    /// Show what the mode shows. Runs before the tap is installed.
    func open()
    /// Do what a key asked for. A mode whose work is done calls `end()`.
    func perform(_ action: Keys.Action)
    /// Hide the panel while the peek key is held.
    func peek(_ hidden: Bool)
    /// Take down what the mode shows or holds. Runs while the tap still holds
    /// the keyboard: drag mode releases the mouse button here, and no key may
    /// reach the app while that button is down.
    func close()
}

extension ModeSession {
    public func open() {}
    public func peek(_ hidden: Bool) {}
    public func close() {}

    /// False when the tap cannot be installed; the mode has ended then.
    @discardableResult
    public func start() -> Bool {
        open()
        guard tap.install(answer: { [weak self] in self?.answer($0) }) else {
            log.line("\(name): keytap install failed — bailing")
            close()
            onEnd(self)
            return false
        }
        log.line("\(name): mode entered")
        return true
    }

    /// End the mode from outside. Does nothing when it has already ended.
    public func stop() {
        guard tap.isInstalled else { return }
        if !hasMadeWay { leave() }
        tap.uninstall()
    }

    /// End the mode, but keep the keyboard until `stop()`, because another mode
    /// comes next. To read its targets can take a second, and what the user
    /// types meanwhile is for that mode.
    func makeWay() {
        guard tap.isInstalled, !hasMadeWay else { return }
        leave()
        tap.hold()
    }

    private func leave() {
        close()
        log.line("\(name): mode exited")
    }

    var hasMadeWay: Bool { tap.isHolding }
    public var isOver: Bool { hasMadeWay }

    func end() {
        guard tap.isInstalled else { return }
        stop()
        onEnd(self)
    }

    private func answer(_ reply: KeyReply<Keys.Action>) {
        switch reply {
        case .swallow, .pass: break
        case .perform(let action), .performAndPass(let action): perform(action)
        case .quit, .leave: end()
        case .peek(let hidden): peek(hidden)
        }
    }
}
