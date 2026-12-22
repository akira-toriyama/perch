// Orchestrator. Owns the hotkey monitor, AX source, overlay, and
// the live config. Every way into a mode is a command: the hotkey, a
// client's `perch overlay --<verb>` over DNC and a Cmd+Shift re-entry all
// call `run(_:)`, and `CurrentMode` keeps at most one mode up. `.activate`
// runs the full flow:
//   1. source.enumerate()         AX walk in the adapter
//   2. Labeler.assign → hints     pure logic in Core
//   3. HintMode.start()           paints the overlay, installs its
//                                  KeyTap (CGEventTap), returns
//                                  immediately — a resolved label
//                                  comes back via onResolve
//   4. on resolve →
//      source.act(id:as: action)  dispatches the chosen HintAction
//                                  (press / rightClick / focus /
//                                  copyTitle, picked by which
//                                  modifier was held)

import AppKit
import CoreGraphics
import DaemonKit
import FileWatch
import Foundation
import PerchCore
import PerchAdapterMacOS

@MainActor
final class Controller {

    private var live: LiveConfig
    private var config: PerchConfig { live.config }
    private let source: AXUIElementSource
    private let overlay: OverlayWindow
    private let sound: SoundPlayer
    // Created in `start()` because the callback captures `self` — a
    // self-capturing closure can't be passed during the initializer
    // (Swift forbids accessing self before all stored properties are
    // set). Holding it as Optional keeps the type checker happy and
    // matches its lifecycle (only set while the daemon is running).
    private var hotkey: HotkeyMonitor?
    private let mode = CurrentMode<ControlCommand>()

    /// The sill FileWatch watcher on `~/.config/perch/config.toml`,
    /// which calls `reload(cause: "fs")` once per save so users don't
    /// need `perch daemon --reload` after every edit. `runServer` arms
    /// it before the first config load (so no save is lost in between)
    /// and hands it over here; the Controller only keeps it alive for
    /// as long as the daemon runs.
    private let configWatcher: FileWatcher

    init(config: PerchConfig, configWatcher: FileWatcher) {
        self.live = LiveConfig(file: config)
        self.configWatcher = configWatcher
        self.source = AXUIElementSource(config: config)
        self.sound = SoundPlayer(config: config)
        self.overlay = OverlayWindow(config: config)
    }

    func start() {
        // The hotkey callback is @Sendable + nonisolated (Carbon
        // dispatches it from the main thread but Swift 6 sees it as
        // task-isolated). Hop explicitly onto the main actor so the
        // @MainActor-isolated `run(_:)` is callable.
        let monitor = HotkeyMonitor { [weak self] in
            Task { @MainActor in self?.run(.activate) }
        }
        monitor.install(combo: config.hotkey.active)
        self.hotkey = monitor
        installControlObserver()
        installAppActivationObserver()
        // Catch the case where perch starts WHILE a Chromium app is
        // already frontmost — the activation notification only fires
        // on subsequent switches, so we'd miss the very first one.
        if let front = NSWorkspace.shared.frontmostApplication,
           let bid = front.bundleIdentifier {
            source.prewarm(pid: front.processIdentifier, bundleID: bid)
        }
        writeStatus(reason: "start")
        log.line("controller: started")
    }

    func reload(cause: String) {
        log.line("config: reloading (\(cause))")
        // Local name avoids shadowing the `source: AXUIElementSource`
        // stored property used later in this method.
        let configSource = (try? String(contentsOfFile: PerchConfig.path,
                                        encoding: .utf8)) ?? ""
        for w in PerchConfig.loadWarnings(configSource) { log.line(w) }
        let new = PerchConfig.load()
        let hotkeyChanged = new.hotkey.active != config.hotkey.active
        live = LiveConfig(file: new)
        configChanged()
        if hotkeyChanged {
            hotkey?.install(combo: new.hotkey.active)
        }
        writeStatus(reason: "reload")
    }

    /// Hand the config to everything that keeps a copy. A mode reads `config`
    /// when it is entered.
    private func configChanged() {
        source.updateConfig(config)
        overlay.updateConfig(config)
        sound.updateConfig(config)
    }

    /// The switch is exhaustive, so a command that the CLI can post and the
    /// daemon does not handle cannot compile.
    private func run(_ command: ControlCommand) {
        switch command {
        case .reload:   reload(cause: "ipc")
        case .quit:
            // Reverse the renderer-AX wake on every Chromium / Electron
            // app we touched, so perch doesn't leak
            // `AXEnhancedUserInterface = true` past its own lifetime (#33).
            source.clearRendererWake()
            exit(0)
        case .cancel:   mode.end()
        case .activate: enterHints(command) { $0.enumerate() }
        case .regional: enterHints(command) { $0.enumerateRegions() }
        case .vision:
            enterHints(command, on: CGDisplayBounds(CGMainDisplayID())) { $0.enumerateVision() }
        case .search:   enterSearch(command, .pillsOverElements) { $0.enumerate() }
        case .menu:     enterSearch(command, .verticalList) { $0.enumerateMenu() }
        case .windows:  enterSearch(command, .verticalList) { $0.enumerateWindows() }
        case .emoji:    enterSearch(command, .verticalList) { $0.enumerateEmoji() }
        case .grid:     enterGrid(command, maxDepth: 1)
        case .rgrid:    enterGrid(command, maxDepth: config.grid.maxDepth)
        case .scroll:
            enter(command) { ScrollMode(cancelKey: config.hotkey.cancel, onEnd: $0) }
        case .nudge:
            enter(command) { NudgeMode(cancelKey: config.hotkey.cancel, onEnd: $0) }
        case .drag:
            enter(command) { DragMode(cancelKey: config.hotkey.cancel, onEnd: $0) }
        }
    }

    private func enter(
        _ command: ControlCommand,
        _ make: (_ onEnd: @escaping (any ModeSession) -> Void) -> any ModeSession
    ) {
        if mode.enter(command, make) {
            writeStatus(reason: "\(command.rawValue) mode")
        }
    }

    /// `frame` is divided instead of all the screens: the element of a chord
    /// `g`. Cmd+Shift there enters `--rgrid` over all the screens again.
    private func enterGrid(
        _ command: ControlCommand, maxDepth: Int, frame: CGRect? = nil
    ) {
        enter(command) { onEnd in
            GridMode(
                config: config,
                maxDepth: maxDepth,
                initialFrame: frame,
                sound: sound,
                onReenter: { [weak self] in self?.run(command) },
                onEnd: onEnd)
        }
    }

    /// Chord `g`: the recursive grid inside the element of `hint`. To divide
    /// an element as small as a button is meaningless, so it is pressed.
    private func enterNestedGrid(in hint: Hint) {
        let f = hint.element.frame
        let threshold = CGFloat(config.grid.nestMinSize)
        if f.width < threshold || f.height < threshold {
            log.line("controller: nestedGrid → too small "
                     + "(\(Int(f.width))×\(Int(f.height))) "
                     + "→ AXPress fallback")
            _ = source.act(id: hint.element.id, as: .press)
            return
        }
        enterGrid(.rgrid, maxDepth: config.grid.maxDepth, frame: f)
    }

    /// The modes that filter what `read` returns by a typed query.
    private func enterSearch(
        _ command: ControlCommand,
        _ renderMode: SearchRenderMode,
        _ read: (AXUIElementSource) -> [UIElement]
    ) {
        enter(command) { onEnd in
            SearchMode(
                elements: read(source),
                config: config,
                renderMode: renderMode,
                sound: sound,
                onResolve: { [weak self] element, action in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        _ = self.source.act(id: element.id, as: action)
                        self.writeStatus(
                            reason: "\(command.rawValue) → \(action.rawValue)")
                        self.enterAgain(command, after: action)
                    }
                },
                onEnd: onEnd)
        }
    }

    /// The modes that put a hint on each element that `read` returns. `display`
    /// is the CG frame of the display that the elements are on.
    private func enterHints(
        _ command: ControlCommand,
        on display: CGRect? = OverlayCoords.focusedDisplayFrame(),
        _ read: (AXUIElementSource) -> [UIElement]
    ) {
        let label = command.rawValue
        mode.enter(command) { onEnd in
            let elements = read(source)
            guard !elements.isEmpty else {
                log.line("\(label): no labelable elements — dismissing")
                return nil
            }
            let hints = Labeler.assign(
                elements: elements,
                alphabet: config.labels.alphabet,
                prioritiseCenter: config.labels.prioritiseCenter,
                area: display ?? .zero)
            log.line("\(label): \(hints.count) hint(s)")
            sound.playActivate()
            return HintMode(
                hints: hints,
                // Not the frontmost app of this moment: the focus can move
                // while the elements are read, and the overrides of another
                // app would apply.
                bundleID: source.lastEnumeratedBundleID,
                config: config,
                overlay: overlay,
                sound: sound,
                onResolve: { [weak self] hint, action in
                    guard let self else { return }
                    if action == .nestedGrid {
                        self.enterNestedGrid(in: hint)
                    } else {
                        _ = self.source.act(id: hint.element.id, as: action)
                    }
                    self.writeStatus(
                        reason: "\(label) → \(hint.keys) (\(action.rawValue))")
                    self.enterAgain(command, after: action)
                },
                onEnd: onEnd)
        }
    }

    /// Cmd+Shift enters the same mode again. On the next turn of the run
    /// loop, so that the action lands before the elements are read again.
    private func enterAgain(_ command: ControlCommand, after action: HintAction) {
        guard action == .pressContinuous else { return }
        DispatchQueue.main.async { [weak self] in self?.run(command) }
    }

    /// Subscribe to app-activation notifications so we can pre-warm
    /// Chromium / Electron renderer-AX the moment the user switches
    /// to such an app (#28). Without this, the first hotkey press
    /// after focus-change sees an empty page subtree — Chrome's
    /// renderer-AX wakes asynchronously and is only populated by
    /// the time the user's second activation lands.
    ///
    /// `NSWorkspace.didActivateApplicationNotification` fires on
    /// the main `OperationQueue` (not the main actor under Swift
    /// 6's isolation model), hence the explicit hop. Bundle-id
    /// filtering happens inside `AXUIElementSource.prewarm` so
    /// non-Chromium activations are essentially free.
    private func installAppActivationObserver() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication,
                  let bid = app.bundleIdentifier
            else { return }
            let pid = app.processIdentifier
            Task { @MainActor [weak self] in
                self?.source.prewarm(pid: pid, bundleID: bid)
            }
        }
    }

    /// Every command a client posts over the link (sill DaemonKit) reaches
    /// `handleControl` on the main actor.
    private func installControlObserver() {
        PerchApp.link.observe { [weak self] message in
            self?.handleControl(message.command)
        }
    }

    /// One control command from a client (see `ControlCommand`). A wire
    /// string this build does not know (a newer client) is logged and
    /// ignored.
    private func handleControl(_ wire: String) {
        if wire.hasPrefix(ControlCommand.themePrefix) {
            let name = String(wire.dropFirst(ControlCommand.themePrefix.count))
            log.line("controller: --theme=\(name) received")
            live.overrideTheme(name)
            configChanged()
            writeStatus(reason: live.themeOverride.map { "theme override → \($0)" }
                        ?? "theme override cleared")
            return
        }
        guard let command = ControlCommand(rawValue: wire) else {
            log.line("controller: unknown ipc command \"\(wire)\"")
            return
        }
        log.line("controller: \(command.verb) received")
        run(command)
    }

    private func writeStatus(reason: String) {
        // Discovered WKWebView-host bundles (issue #38) — empty for
        // the common case so the file stays the same shape; only
        // surfaces once perch has seen a WebArea outside the static
        // Chromium allow-list. Sorted in the source so output is
        // stable between calls.
        let discovered = source.discoveredWebBearingBundles
        let discoveredLine = discovered.isEmpty
            ? ""
            : "discovered-web-bundles: "
                + discovered.joined(separator: ", ") + "\n"
        let text = """
        perch: running
        hotkey: \(config.hotkey.active)
        alphabet: \(config.labels.alphabet)
        roles: \(config.behavior.roles.count)
        excludes: \(config.behavior.excludeApps.count)
        \(discoveredLine)last: \(reason) @ \(Date())
        """
        do {
            try PerchApp.link.writeStatus(text)
        } catch {
            log.line("status: cannot write \(PerchApp.link.statusPath) — \(error)")
        }
    }
}
