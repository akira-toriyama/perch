// Entry point. Bare `perch` runs the agent (install the hotkey, wait);
// every other argv is a yabai-style `perch <domain> --<verb> [VALUE]`
// command, resolved against `PerchCLI.grammar` by sill CLIKit, whose
// outcome `CLIKit.finish` writes before exiting — the CLI's one exit site.
//
// `@main enum PerchApp` — NOT top-level `main.swift`. The enum form keeps
// `@testable import PerchApp` working for PerchAppTests without launching
// the daemon (same trap as stroke / facet / ws-tabs — don't reintroduce
// main.swift).

import AppKit
import CLIKit
import DaemonKit
import FileWatch
import Foundation
import PerchAdapterMacOS
import PerchCore

@main
enum PerchApp {

    @MainActor
    static func main() {
        let argv = Array(CommandLine.arguments.dropFirst())
        if let outcome = CLIKit.dispatch(argv, PerchCLI.grammar(version: version)) {
            CLIKit.finish(outcome)
        }
        runServer()
    }

    /// The marketing version (`CFBundleShortVersionString`) that package.sh
    /// and the Homebrew formula stamp into Perch.app from the release tag. A
    /// binary run outside the bundle (`.build/…/perch`) has no Info.plist,
    /// so it says it is a development build instead of a stale number.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "(development build)"
    }

    @MainActor
    private static func runServer() -> Never {
        // Become THE daemon before anything a second one would fight over
        // (the hotkey, the key taps, the status file): hold
        // /tmp/perch.lock for the life of the process (sill DaemonKit).
        // While another perch daemon holds it, this one exits 1 and says
        // which pid has it.
        do {
            try link.claim(trace: { log.line("daemon-link: \($0)") })
        } catch {
            log.line("perch: \(error) — exiting")
            FileHandle.standardError.write(Data("perch: \(error)\n".utf8))
            exit(1)
        }

        // Refresh the taplo schema sidecar next to the user config so
        // editor completion/validation just works (idempotent; writes
        // only on change, and the config watcher reloads on config.toml
        // alone — a sibling written into its directory is not a change —
        // so the write can't trigger a hot-reload).
        // Best-effort: a failure is non-fatal, so it never blocks start.
        PerchConfig.installSchema()

        // Hot reload (sill FileWatch), armed BEFORE the first load: its
        // baseline is config.toml as it is now, so a save that lands
        // between this load and the Controller's start is a reload instead
        // of being lost. It follows the path through an editor's atomic
        // save and waits for a missing file or ~/.config/perch/ without
        // creating either. The Controller is built from the loaded config,
        // so the watcher reaches it through this weak reference, set once
        // it exists; a change can only be delivered from the run loop,
        // after that.
        weak var controller: Controller?
        let watcher = FileWatcher(
            path: PerchConfig.path,
            trace: { log.line("config-watch: \($0)") },
            onChange: { controller?.reload(cause: "fs") })
        watcher.start()

        // A1: validate-then-warn on the load path — surface the schema
        // violations the lenient load() silently clamps/ignores, but DO NOT
        // reject; the daemon keeps loading with clamped defaults.
        let source = (try? String(contentsOfFile: PerchConfig.path,
                                  encoding: .utf8)) ?? ""
        for w in PerchConfig.loadWarnings(source) { log.line(w) }

        let cfg = PerchConfig.load()

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)            // LSUIElement: no Dock icon
        AXTrust.ensureTrusted()

        let running = Controller(config: cfg, configWatcher: watcher)
        controller = running
        running.start()

        log.line("perch: server running, hotkey=\(cfg.hotkey.active)")
        // The Controller (and the watcher it holds) must outlive the run
        // loop by contract, not by the optimizer's choice of where a
        // local's last use is.
        withExtendedLifetime(running) { app.run() }
        exit(0)
    }
}
