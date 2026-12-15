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
/// the wire cannot drift apart. The one parameterised command,
/// `overlay --theme NAME`, posts `theme:NAME` (`theme(_:)`), and the empty
/// name clears the override.
enum ControlCommand: String, CaseIterable, Sendable {
    // `overlay` — mode entry, in the order help lists them.
    case activate, scroll, search, regional, menu, windows, emoji
    case grid, rgrid, nudge, drag, vision, cancel
    // `daemon` — lifecycle.
    case reload, quit

    /// The CLI flag that posts this command.
    var verb: String { "--\(rawValue)" }

    /// The prefix of the theme-override wire command.
    static let themePrefix = "theme:"

    /// The wire string `overlay --theme NAME` posts.
    static func theme(_ name: String) -> String { themePrefix + name }
}
