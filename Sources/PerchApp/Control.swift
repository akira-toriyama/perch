// The daemon's link to its own CLI: sill DaemonKit (sill
// docs/daemon-link.md). A client verb (`perch daemon --reload`, `perch
// overlay --grid`, …) checks that a daemon holds `/tmp/perch.lock`, then
// posts one command string; the daemon's `Controller.installControlObserver`
// reacts on the main actor, and the daemon rewrites `/tmp/perch.status` for
// `daemon --show`.

import DaemonKit
import Foundation

extension PerchApp {
    /// The one link both halves use. The DNC name and the status path are
    /// FROZEN wire (the lock path is DaemonKit's default,
    /// `/tmp/perch.lock`). The name is deliberately distinct from the
    /// bundle id, so the bundle id can change without breaking older
    /// clients.
    static let link = DaemonLink(app: "perch", controlName: "com.perch.app.control")
}

/// The commands a client posts to the running daemon, and the vocabulary
/// the daemon's control observer switches over — one list, so a command the
/// daemon does not handle cannot compile.
///
/// `rawValue` is the wire string, FROZEN: a new CLI drives an old daemon
/// and vice versa. Each CLI verb is `--<rawValue>` in its domain (`overlay
/// --grid` posts `grid`, `daemon --reload` posts `reload`), so the verb and
/// the wire cannot drift apart. `overlay --theme` is not a command here:
/// `ControlRequest` carries it.
enum ControlCommand: String, CaseIterable, Sendable {
    // `overlay` — mode entry, in the order help lists them.
    case activate, scroll, search, regional, menu, windows, emoji
    case grid, rgrid, nudge, drag, vision, cancel
    // `daemon` — lifecycle.
    case reload, quit

    /// The CLI flag that posts this command.
    var verb: String { "--\(rawValue)" }
}

/// What one notification asks of the daemon: a command, a theme override, or
/// both. `overlay --grid --theme NAME` is ONE notification: the CLI exits as
/// soon as it has posted, and the second of two notifications arrived in only
/// 13 of 40 runs (measured on 2026-12-22).
struct ControlRequest: Equatable, Sendable {
    /// The override to set before the command runs. The empty name clears it.
    var theme: String?
    var command: ControlCommand?

    /// The prefix of the command that only sets the override, FROZEN.
    private static let themePrefix = "theme:"
    /// The `userInfo` key of the override that goes with a command, FROZEN.
    private static let themeKey = "theme"

    /// What the client posts, or nil when there is nothing to ask.
    var message: DaemonLink.Message? {
        if let command {
            DaemonLink.Message(
                command: command.rawValue,
                strings: theme.map { [Self.themeKey: $0] } ?? [:])
        } else {
            theme.map { DaemonLink.Message(command: Self.themePrefix + $0) }
        }
    }

    init(_ command: ControlCommand?, theme: String? = nil) {
        self.command = command
        self.theme = theme
    }

    /// Nil when this build does not know the command, as from a newer client.
    init?(_ message: DaemonLink.Message) {
        if message.command.hasPrefix(Self.themePrefix) {
            self.init(nil, theme: String(message.command.dropFirst(Self.themePrefix.count)))
        } else if let command = ControlCommand(rawValue: message.command) {
            self.init(command, theme: message.strings[Self.themeKey])
        } else {
            return nil
        }
    }
}
