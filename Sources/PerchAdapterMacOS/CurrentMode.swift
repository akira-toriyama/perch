/// The one mode that is up, and the one rule for entering a mode: the verb of
/// the mode that is up ends it, and every other verb takes its place.
///
/// `Verb` says which mode it is, not the class of the session: four verbs run
/// a `SearchMode`, three a `HintMode` and two a `GridMode`.
@MainActor
public final class CurrentMode<Verb: Equatable> {
    private var current: (verb: Verb, session: any ModeSession)?

    public init() {}

    /// `make` runs after the last mode has left the screen, so it reads one
    /// without that mode's overlay. The last mode lets go of the keyboard only
    /// when the next one has it: a key typed in between would reach the app.
    /// `make` gives the mode the `onEnd` it receives, and returns nil when
    /// there is nothing to enter. True when a mode started.
    @discardableResult
    public func enter(
        _ verb: Verb,
        _ make: (_ onEnd: @escaping (any ModeSession) -> Void) -> (any ModeSession)?
    ) -> Bool {
        // A mode that has made way is over, and only waits for this call.
        let isUp = current.map { $0.verb == verb && !$0.session.hasMadeWay } ?? false
        let last = current?.session
        current = nil
        defer { last?.stop() }
        guard !isUp else { return false }
        last?.makeWay()
        guard let session = make({ [weak self] in self?.ended($0) })
        else { return false }
        current = (verb, session)
        return session.start()
    }

    /// End the mode that is up, if any.
    public func end() {
        current?.session.stop()
        current = nil
    }

    private func ended(_ session: any ModeSession) {
        if current?.session === session { current = nil }
    }
}
