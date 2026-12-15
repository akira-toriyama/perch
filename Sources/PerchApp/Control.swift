// Daemon IPC over DistributedNotificationCenter. Same pattern as
// stroke / facet: a client verb (`perch daemon --reload`, `perch overlay
// --grid`, …) posts one command string here; the server's
// `Controller.installControlObserver` reacts on the main thread.
//
// Notification name is deliberately distinct from the bundle id
// so the bundle id can change without breaking older clients.

import Foundation

public let controlNotificationName = "com.perch.app.control"
public let statusPath = "/tmp/perch.status"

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
