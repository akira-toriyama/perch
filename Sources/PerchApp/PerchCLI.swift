import AppKit
import CLIKit
import ConfigSchema
import DaemonKit
import Foundation
import PerchAdapterMacOS
import PerchCore

/// perch's whole command line, declared once as a sill CLIKit grammar
/// (sill `docs/clikit.md`). How argv resolves, which handler runs, `--help`
/// (whole and per domain), `--version`, every usage error and the EXIT
/// CODES table are derived from this one table; perch keeps only the
/// vocabulary, the summaries, and each handler. Adding a flag means adding
/// it here — never an `if argv.contains(...)` in `main`.
///
/// Every handler returns a `CLIKit.Outcome` instead of printing and
/// exiting, so `PerchAppTests` can resolve every route and run the handlers
/// that need no daemon; `PerchApp.main` hands the outcome to `CLIKit.finish`,
/// the CLI's one exit site. Because argv is resolved in full before any
/// handler runs, a typo never half-fires a command (reject before act).
enum PerchCLI {

    /// The grammar for a build whose version is `version` — a parameter
    /// because the executable reads it from the bundle it runs in.
    static func grammar(version: String) -> CLIKit.Grammar {
        CLIKit.Grammar(
            tool: "perch", version: version,
            summary: "keyboard-driven UI navigator for macOS",
            bare: "run as agent (waits for the hotkey)",
            domains: [
                CLIKit.Domain(
                    "overlay", "hint / mode entry (needs a running daemon)",
                    verbs: overlayModes.map { mode in
                        CLIKit.Verb(mode.command.verb, mode.summary, modifiers: ["--theme"],
                                    needsDaemon: true, run: { inv in overlay(mode.command, inv) })
                    },
                    modifiers: [
                        CLIKit.Modifier(
                            "--theme", .takes("NAME"),
                            "live theme override until `daemon --reload` ('' clears it):\n"
                                + "a built-in theme, `random`, or an [overlay.themes.<name>]\n"
                                + "custom palette",
                            needsDaemon: true, standalone: { inv in overlay(nil, inv) }),
                    ]),
                CLIKit.Domain(
                    "daemon", "lifecycle (needs a running daemon)",
                    verbs: [
                        CLIKit.Verb(ControlCommand.reload.verb,
                                    "re-read ~/.config/perch/config.toml\n"
                                        + "(also clears an `overlay --theme` override)",
                                    needsDaemon: true, run: { _ in send(.reload) }),
                        CLIKit.Verb("--show", "print the active hotkey, alphabet and last event",
                                    needsDaemon: true, run: showStatus),
                        CLIKit.Verb(ControlCommand.quit.verb, "stop the running daemon",
                                    needsDaemon: true, run: { _ in send(.quit) }),
                    ]),
                CLIKit.Domain(
                    "config", "settings (no daemon required)",
                    verbs: [
                        CLIKit.Verb("--validate",
                                    "check config.toml against the schema; exit 1 when it\n"
                                        + "cannot be read, is not TOML or breaks the schema",
                                    run: validate),
                        CLIKit.Verb("--doctor",
                                    "health report: Accessibility, config, daemon, hotkey,\n"
                                        + "screens, frontmost app, log file",
                                    modifiers: ["--json"], run: doctor),
                        CLIKit.Verb("--emit-schema",
                                    "print the config.toml JSON Schema (Draft-07); the repo's\n"
                                        + "copy is `perch config --emit-schema > config.schema.json`",
                                    run: emitSchema),
                    ],
                    modifiers: [
                        CLIKit.Modifier("--json", "the same report as JSON"),
                    ]),
                CLIKit.Domain(
                    "ax", "accessibility diagnostics (no daemon required)",
                    verbs: [
                        CLIKit.Verb("--dump",
                                    "every AX element perch would label in the frontmost app\n"
                                        + "(\"why is there no hint on this?\")",
                                    run: axDump),
                        CLIKit.Verb("--tree",
                                    "the raw AX tree of the focused window, before any filter\n"
                                        + "(an element that never reaches the filter chain)",
                                    run: axTree),
                        CLIKit.Verb("--regions",
                                    "what `overlay --regional` would label\n"
                                        + "(tune [regional].min-width / min-height)",
                                    run: axRegions),
                    ]),
            ],
            exitCodes: [
                1: "the command failed (stderr says why): config.toml cannot be read,\n"
                    + "is not TOML or breaks the schema (config --validate), a config\n"
                    + "--doctor check failed, or ax --* has no Accessibility grant or no\n"
                    + "frontmost app",
            ],
            footer: """
            ENVIRONMENT
              PERCH_DEBUG    set (any value) to log debug lines and mirror
                             /tmp/perch.log to stderr

            CONFIG
              ~/.config/perch/config.toml is the single source of truth.
              perch never writes to it.

            DOCS
              https://github.com/akira-toriyama/perch
            """)
    }

    // MARK: - overlay domain (mode entry over DNC)

    /// One `overlay` verb: the command it posts and the summary help prints.
    struct OverlayMode: Sendable {
        let command: ControlCommand
        let summary: String
    }

    /// The overlay verbs, in help order. Each one's flag is its command's
    /// wire string (`ControlCommand.verb`).
    static let overlayModes: [OverlayMode] = [
        OverlayMode(command: .activate, summary: "show the hint overlay now (the hotkey's CLI twin)"),
        OverlayMode(command: .scroll, summary: "scroll mode (j / k / d / u / gg / G; esc exits)"),
        OverlayMode(command: .search, summary: "search mode: type, then 1-9 picks a match"),
        OverlayMode(command: .regional,
                    summary: "regional mode: label large containers (article / pane /\n"
                        + "image) instead of every clickable leaf"),
        OverlayMode(command: .menu,
                    summary: "menu search: fuzzy-search the frontmost app's whole menu\n"
                        + "bar, hidden commands included; 1-9 picks"),
        OverlayMode(command: .windows,
                    summary: "window switcher: fuzzy-search every window of every app;\n"
                        + "1-9 raises it and activates its app"),
        OverlayMode(command: .emoji,
                    summary: "emoji picker: search a curated table by name; 1-9 types\n"
                        + "the glyph at the caret (no pasteboard)"),
        OverlayMode(command: .grid,
                    summary: "coordinate grid: type a cell's label to click there\n"
                        + "(Shift right-clicks, Cmd only moves the cursor)"),
        OverlayMode(command: .rgrid,
                    summary: "recursive grid: each pick subdivides the cell, up to\n"
                        + "[grid].max-depth levels; Enter clicks, Backspace pops"),
        OverlayMode(command: .nudge,
                    summary: "arrow-nudge the cursor (1 px, Shift 10, Alt 100, Cmd to\n"
                        + "the edge); Space or Enter clicks and exits"),
        OverlayMode(command: .drag,
                    summary: "keyboard drag: nudge to A, `d` grabs, nudge to B, `d`\n"
                        + "releases (esc releases safely)"),
        OverlayMode(command: .vision,
                    summary: "Vision-OCR hints: every word on the main display becomes\n"
                        + "a hint (needs the Screen Recording grant)"),
        OverlayMode(command: .cancel, summary: "dismiss whichever mode is up"),
    ]

    /// An `overlay` verb, or `--theme NAME` alone (`mode` nil). `--theme ''`
    /// clears the override.
    @MainActor
    static func overlay(_ mode: ControlCommand?, _ inv: CLIKit.Invocation) -> CLIKit.Outcome {
        let request = ControlRequest(mode, theme: inv.value("--theme"))
        guard let message = request.message else { return .ok() }
        return PerchApp.link.send(message.command, userInfo: message.strings)
    }

    // MARK: - daemon domain (lifecycle)

    @MainActor
    static func send(_ command: ControlCommand) -> CLIKit.Outcome {
        PerchApp.link.send(command.rawValue)
    }

    /// `daemon --show`: the status file the daemon rewrites on start,
    /// reload and every activation (DNC cannot reply), read only while a
    /// daemon holds the lock — the file outlives the daemon.
    @MainActor
    static func showStatus(_: CLIKit.Invocation) -> CLIKit.Outcome {
        PerchApp.link.showStatus()
    }

    // MARK: - config domain (standalone)

    @MainActor
    static func validate(_: CLIKit.Invocation) -> CLIKit.Outcome {
        validation(of: PerchConfig.file.load())
    }

    /// `config --validate`: exit 1 with every reason on stderr when the file
    /// cannot be read, is not TOML or breaks the schema, and exit 0 with a
    /// one-line summary of the config when the daemon uses the file as it is
    /// written. What is worth knowing about a valid file comes before the
    /// summary.
    static func validation(of load: ConfigLoad<PerchConfig>) -> CLIKit.Outcome {
        let lines = (load.messages + (load.root?.notes ?? [])).map { "perch: \($0)" }
        guard load.isValid, let cfg = load.root else {
            return .fail(1, lines.joined(separator: "\n"))
        }
        // Per-app overrides and synonym groups surface only when present —
        // the at-a-glance proof that those sections parsed (issue #37).
        let perApp = cfg.behavior.perApp.isEmpty
            ? "" : ", \(cfg.behavior.perApp.count) per-app override(s)"
        let synonyms = cfg.search.synonyms.isEmpty
            ? "" : ", \(cfg.search.synonyms.count) synonym group(s)"
        let summary = "perch: loaded hotkey=\(cfg.hotkey.active), "
            + "alphabet=\"\(cfg.labels.alphabet)\", "
            + "\(cfg.behavior.roles.count) role(s)\(perApp)\(synonyms)"
        return .ok((lines + [summary]).joined(separator: "\n"))
    }

    @MainActor
    static func doctor(_ inv: CLIKit.Invocation) -> CLIKit.Outcome {
        Doctor.report(Doctor.Facts.gather()).outcome(json: inv.has("--json"))
    }

    /// The schema exactly as `config.schema.json` commits it — not `.ok`,
    /// which would append a newline the file does not have.
    @MainActor
    static func emitSchema(_: CLIKit.Invocation) -> CLIKit.Outcome {
        CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stdout: PerchConfig.file.spec.jsonSchema())
    }

    // MARK: - ax domain (standalone diagnostics)

    /// `ax --dump`: every AX element perch's filter chain would label in
    /// the frontmost app, one line each. If the missing element is listed,
    /// the bug is in labelling / rendering; if not, in the AX walk or the
    /// filter chain (compare with `ax --tree`: the log does not name the
    /// stage that dropped an element).
    @MainActor
    static func axDump(_: CLIKit.Invocation) -> CLIKit.Outcome {
        dump(label: "dump-ax") { $0.enumerate() }
    }

    /// `ax --regions`: `ax --dump` for regional mode — the containers
    /// `overlay --regional` would label under the current
    /// `[regional].min-width / min-height` floor.
    @MainActor
    static func axRegions(_: CLIKit.Invocation) -> CLIKit.Outcome {
        dump(label: "dump-regions") { $0.enumerateRegions() }
    }

    /// `ax --tree`: the raw AX tree of the focused window, before the
    /// role allow-list, the press check or the window clamp — for an
    /// element that never reaches the filter chain (a web view whose AX
    /// content the backend has not woken yet).
    @MainActor
    static func axTree(_: CLIKit.Invocation) -> CLIKit.Outcome {
        guard AXTrust.isTrusted() else { return axNotGranted }
        guard NSWorkspace.shared.frontmostApplication != nil else { return noFrontmost }
        var text = ""
        AXDump.dumpRawTree(to: &text)
        return CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stdout: text)
    }

    /// The shared body of `ax --dump` / `ax --regions`; the two outputs
    /// stay greppable the same way (capsule's perch driver reads them).
    @MainActor
    private static func dump(label: String,
                             enumerator: (AXUIElementSource) -> [UIElement]) -> CLIKit.Outcome {
        guard AXTrust.isTrusted() else { return axNotGranted }
        guard let front = NSWorkspace.shared.frontmostApplication else { return noFrontmost }
        let bid = front.bundleIdentifier ?? "<no bundle id>"
        let load = PerchConfig.file.load()
        let elements = enumerator(AXUIElementSource(config: load.root ?? .default))
        var lines = ["perch \(label) → \(bid) (pid \(front.processIdentifier))",
                     "found \(elements.count) labelable element(s):"]
        for (i, e) in elements.enumerated() {
            let title = e.label.isEmpty ? "<no title>" : "\"\(e.label.prefix(60))\""
            let f = e.frame
            // Swift interpolation, not `String(format: "%-15s %@", …)`:
            // passing a Swift String to `%s` / `%@` through CVarArg is
            // undefined and segfaulted on a 184-element Chrome dump.
            let num = String(format: "%3d", i + 1)
            let role = e.role.padding(toLength: 15, withPad: " ", startingAt: 0)
            let pos = String(format: "(%5d,%5d %4d×%4d)",
                             Int(f.minX), Int(f.minY), Int(f.width), Int(f.height))
            lines.append("  \(num)  \(role)  \(pos)  \(title)")
        }
        // A daemon that starts on a refused file runs on the defaults too.
        let refused = load.root == nil
            ? load.messages.map { "perch: \($0)\n" } + ["perch: the defaults are used\n"] : []
        return CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok,
                              stdout: lines.joined(separator: "\n") + "\n",
                              stderr: refused.joined())
    }

    static let noFrontmost = CLIKit.Outcome.fail(
        1, "perch: no frontmost app — focus the window you want to inspect, then re-run.")

    static let axNotGranted = CLIKit.Outcome.fail(
        1,
        "perch: Accessibility not granted — grant it to perch (or to the bundled Perch.app) "
            + "in System Settings → Privacy & Security → Accessibility, then re-run.")
}
