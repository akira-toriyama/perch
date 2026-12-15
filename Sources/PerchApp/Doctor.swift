import AppKit
import CLIKit
import DaemonKit
import Foundation
import PerchAdapterMacOS
import PerchCore

/// `perch config --doctor`: one sill `CLIKit.DoctorReport` — `✓` / `✗`
/// verdicts and `·` facts, aligned text or (`--json`) the same report as
/// JSON. Copying the whole output is the single most useful attachment to a
/// bug report.
///
/// Two halves, so the report is testable without a live machine: `Facts`
/// is everything read from the system (`gather()`, the only half that
/// touches AX, AppKit or the disk), and `report(_:)` is a pure function of
/// it.
///
/// Verdicts (a failure exits 1): Accessibility — hint mode cannot work
/// without it — and a config.toml that does not parse or breaks the schema
/// (the daemon clamps or ignores those keys, so the file is not doing what
/// it says). Everything else is a fact: a missing config.toml (the
/// built-in defaults apply), whether the daemon runs (unless its lock file
/// cannot be read, which fails), the hotkey, alphabet, screens, frontmost
/// app and log file.
enum Doctor {

    struct Facts: Sendable, Equatable {
        var macOS: String
        var accessibility: Bool
        var configPath: String
        /// config.toml's text; nil when there is no file.
        var configSource: String?
        /// The daemon's line, as sill DaemonKit reads the lock: running
        /// (with its pid) or not is a fact; a lock file that cannot be read
        /// fails the report.
        var daemon: CLIKit.DoctorReport.Check
        /// One entry per screen: `x,y w×h`, `(main)` appended to the main one.
        var screens: [String]
        /// `bundle-id (pid N)` of the frontmost app; nil when there is none.
        var frontmost: String?
        var logPath: String
        /// The log file's size in bytes; nil when it does not exist yet.
        var logBytes: Int?

        @MainActor
        static func gather() -> Facts {
            let fm = FileManager.default
            let front = NSWorkspace.shared.frontmostApplication.map {
                "\($0.bundleIdentifier ?? "<no bundle id>") (pid \($0.processIdentifier))"
            }
            return Facts(
                macOS: ProcessInfo.processInfo.operatingSystemVersionString,
                accessibility: AXTrust.isTrusted(),
                configPath: PerchConfig.path,
                configSource: fm.fileExists(atPath: PerchConfig.path)
                    ? (try? String(contentsOfFile: PerchConfig.path, encoding: .utf8)) ?? ""
                    : nil,
                daemon: PerchApp.link.doctorCheck(),
                screens: NSScreen.screens.map { s in
                    "\(Int(s.frame.minX)),\(Int(s.frame.minY)) "
                        + "\(Int(s.frame.width))×\(Int(s.frame.height))"
                        + (s == NSScreen.main ? " (main)" : "")
                },
                frontmost: front,
                logPath: log.path,
                logBytes: (try? fm.attributesOfItem(atPath: log.path))?[.size] as? Int)
        }
    }

    static func report(_ f: Facts) -> CLIKit.DoctorReport {
        typealias Check = CLIKit.DoctorReport.Check
        var checks: [Check] = [.info("macOS", f.macOS)]

        checks.append(.verdict(
            f.accessibility, "Accessibility",
            f.accessibility
                ? "granted"
                : "not granted — open Perch.app and grant it in System Settings →\n"
                    + "Privacy & Security → Accessibility"))

        if let source = f.configSource {
            do {
                let errors = try PerchConfig.validate(source)
                checks.append(errors.isEmpty
                    ? .verdict(true, "Config", f.configPath)
                    : .verdict(false, "Config",
                               "\(f.configPath) — \(errors.count) schema violation(s)\n"
                                   + "`perch config --validate` lists them"))
            } catch {
                checks.append(.verdict(false, "Config",
                                       "\(f.configPath) does not parse — \(error)\n"
                                           + "`perch config --validate` says where"))
            }
        } else {
            checks.append(.info("Config", "no file at \(f.configPath) — the built-in defaults apply\n"
                                    + "(curl the template, see the README)"))
        }

        checks.append(f.daemon)

        // What the daemon would load: the lenient decode of the same text.
        let cfg = PerchConfig.parse(f.configSource ?? "")
        checks.append(.info("Hotkey", "\(cfg.hotkey.active)"))
        checks.append(.info("Cancel key", "\"\(cfg.hotkey.cancel)\""))
        checks.append(.info("Alphabet", "\"\(cfg.labels.alphabet)\" (\(cfg.labels.alphabet.count) chars)"))
        checks.append(.info("Roles", "\(cfg.behavior.roles.count)"))
        if !cfg.behavior.excludeApps.isEmpty {
            checks.append(.info("Excludes", cfg.behavior.excludeApps.joined(separator: ", ")))
        }
        // Per-app overrides (#37): the most actionable line for "why does
        // perch behave differently in Chrome than in Slack?".
        if !cfg.behavior.perApp.isEmpty {
            checks.append(.info("Per-app", cfg.behavior.perApp.keys.sorted().joined(separator: ", ")))
        }

        // An unexpected multi-monitor layout is a frequent cause of "the
        // pills show up nowhere", so every screen is spelled out.
        checks.append(.info("Screens", (["\(f.screens.count) connected"]
            + f.screens.enumerated().map { "\($0.offset): \($0.element)" }).joined(separator: "\n")))

        // The app perch would walk if the hotkey were pressed now — often
        // the missing piece ("perch saw loginwindow, not Chrome").
        checks.append(.info("Frontmost", f.frontmost ?? "none (no app is frontmost)"))

        checks.append(.info("Log", f.logBytes.map { "\(f.logPath) (\($0) bytes)" }
                                ?? "\(f.logPath) (not yet created)"))

        return CLIKit.DoctorReport("perch doctor", checks)
    }
}
