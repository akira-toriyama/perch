import LogKit

/// The process-wide logger: `/tmp/perch.log`, switched by `PERCH_DEBUG`
/// (sill LogKit's family shape — presence is the signal, there is no
/// `--debug` flag). `log.line` always reaches the file; `log.debug` only
/// while the switch is on, and with it on both levels mirror to stderr, so a
/// foreground run (`./run.sh`) streams live while a brew / launchd run stays
/// quiet.
///
/// A global `let`, not an injected value, because every layer logs — the
/// config decode in this module as much as the AX walk in the adapter — and
/// a daemon has exactly one process to log for. It lives in PerchCore so the
/// Adapter and App modules reach it without crossing the layer rules.
public let log = Log(app: "perch")
