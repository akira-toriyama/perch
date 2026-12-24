import CoreGraphics
import PerchCore
@testable import PerchAdapterMacOS

/// Everything that happened, in order. The tests use it on the main actor
/// only.
final class Journal: @unchecked Sendable {
    var lines: [String] = []
}

final class FakeTap: KeyEventSource {
    let journal: Journal
    let works: Bool
    var handlers: KeyHandlers?
    init(_ journal: Journal, works: Bool) {
        self.journal = journal
        self.works = works
    }
    func install(_ handlers: KeyHandlers) -> Bool {
        journal.lines.append("install")
        self.handlers = handlers
        return works
    }
    func hold() {
        journal.lines.append("hold")
    }
    func uninstall() {
        journal.lines.append("uninstall")
    }
}

extension KeyHandlers {
    /// Whether the app gets the key, once the mode has done what it asks for.
    @MainActor func press(_ key: KeyPress) -> Bool {
        let (reachesApp, act) = keyDown(key)
        act()
        return reachesApp
    }
}

struct Letters: KeyVocabulary {
    mutating func press(_ key: KeyPress) -> KeyReply<String> {
        key.bare == "x" ? .leave : .perform(key.bare)
    }
}

@MainActor
final class FakeMode: ModeSession {
    let name = "test"
    let tap: ModeKeyTap<Letters>
    let onEnd: (any ModeSession) -> Void
    let journal: Journal
    var playsItsEnd = false
    var isOver: Bool { playsItsEnd || hasMadeWay }
    init(
        _ journal: Journal, _ source: FakeTap,
        cancelKey: String = "esc", peekKey: String = "", badge: Bool = false,
        onEnd: @escaping (any ModeSession) -> Void
    ) {
        self.journal = journal
        self.tap = ModeKeyTap(
            Letters(), cancelKey: cancelKey, peekKey: peekKey,
            onModifiers: badge ? { _ in journal.lines.append("modifiers") } : nil,
            source: source)
        self.onEnd = onEnd
    }
    func open() { journal.lines.append("open") }
    func close() { journal.lines.append("close") }
    func peek(_ hidden: Bool) { journal.lines.append("peek \(hidden)") }
    func perform(_ action: String) { journal.lines.append("perform \(action)") }
}
