import CLIKit
import ConfigSchema
import Foundation
import Testing
@testable import PerchApp
@testable import PerchCore

/// `config --doctor` built from fixed facts (`Doctor.report` is a pure
/// function of `Doctor.Facts`): which checks are verdicts that fail the
/// report (exit 1) and which are facts that never do.
@Suite struct DoctorTests {

    static let healthy = Doctor.Facts(
        macOS: "Version 26.1 (Build 25B78)",
        accessibility: true,
        config: PerchConfig.file.load(text: "[labels]\nalphabet = \"asdf\"\n"),
        daemon: .info("Daemon", "running (pid 4242)"),
        screens: ["0,0 1920×1080 (main)", "1920,0 2560×1440"],
        frontmost: "com.apple.calculator (pid 42)",
        logPath: "/tmp/perch.log",
        logBytes: 1234)

    func check(_ report: CLIKit.DoctorReport, _ label: String) throws -> CLIKit.DoctorReport.Check {
        try #require(report.checks.first { $0.label == label }, "no \(label) check")
    }

    @Test func aHealthyMachinePasses() throws {
        let report = Doctor.report(Self.healthy)
        #expect(report.title == "perch doctor")
        #expect(report.exitCode == CLIKit.ExitCode.ok)
        #expect(try check(report, "Accessibility").status == .pass)
        #expect(try check(report, "Config").status == .pass)
        #expect(try check(report, "Alphabet").detail == "\"asdf\" (4 chars)")
        #expect(try check(report, "Hotkey").detail == "shift+space")
        #expect(try check(report, "Screens").detail
                == "2 connected\n0: 0,0 1920×1080 (main)\n1: 1920,0 2560×1440")
        #expect(try check(report, "Log").detail == "/tmp/perch.log (1234 bytes)")
    }

    @Test func noAccessibilityFailsTheReport() throws {
        var facts = Self.healthy
        facts.accessibility = false
        let report = Doctor.report(facts)
        #expect(try check(report, "Accessibility").status == .fail)
        #expect(report.exitCode == CLIKit.DoctorReport.failureExitCode)
    }

    /// No config.toml is a fact, not a failure: the built-in defaults apply.
    @Test func aMissingConfigIsAFact() throws {
        var facts = Self.healthy
        facts.config = ConfigFile("/nonexistent/config.toml", seed: .default,
                                  spec: PerchConfig.configSpec).load()
        let report = Doctor.report(facts)
        #expect(try check(report, "Config").status == .info)
        #expect(try check(report, "Alphabet").detail
                == "\"\(PerchConfig.defaultAlphabet)\" (\(PerchConfig.defaultAlphabet.count) chars)")
        #expect(report.exitCode == CLIKit.ExitCode.ok)
    }

    /// A config the daemon would clamp or ignore part of fails the report,
    /// the same verdict `config --validate` gives.
    @Test func aConfigThatBreaksTheSchemaFails() throws {
        var facts = Self.healthy
        facts.config = PerchConfig.file.load(text: "[overlay]\nbogus-key = 1\n")
        let config = try check(Doctor.report(facts), "Config")
        #expect(config.status == .fail)
        #expect(config.detail.contains("1 schema violation(s)"))
    }

    /// The daemon runs on the defaults when it starts on this file, and the
    /// other lines of the report say so.
    @Test func aConfigThatIsNotTOMLFails() throws {
        var facts = Self.healthy
        facts.config = PerchConfig.file.load(text: "[labels]\nalphabet = \"asdf\"\n[overlay\n")
        let report = Doctor.report(facts)
        #expect(try check(report, "Config") == .verdict(
            false, "Config", facts.config.messages.joined(separator: "\n")))
        #expect(try check(report, "Alphabet").detail.contains(PerchConfig.defaultAlphabet))
    }

    /// The daemon's line is sill DaemonKit's, carried into the report
    /// unchanged and in its place after Config: running or not is a fact.
    @Test func theDaemonLineIsTheLinksCheck() throws {
        let report = Doctor.report(Self.healthy)
        #expect(try check(report, "Daemon") == .info("Daemon", "running (pid 4242)"))
        let labels = report.checks.map(\.label)
        #expect(labels.firstIndex(of: "Daemon") == labels.firstIndex(of: "Config").map { $0 + 1 })

        var facts = Self.healthy
        facts.daemon = .info("Daemon", "not running — start it with `perch`")
        #expect(Doctor.report(facts).exitCode == CLIKit.ExitCode.ok)
    }

    /// A lock file the doctor cannot read means it cannot tell whether a
    /// daemon runs, and that fails the report.
    @Test func anUnreadableDaemonLockFailsTheReport() throws {
        var facts = Self.healthy
        facts.daemon = .verdict(false, "Daemon",
                                "cannot tell whether it is running — /tmp/perch.lock: open: Permission denied")
        let report = Doctor.report(facts)
        #expect(try check(report, "Daemon").status == .fail)
        #expect(report.exitCode == CLIKit.DoctorReport.failureExitCode)
    }

    @Test func absentFrontmostAndLogAreSpelledOut() throws {
        var facts = Self.healthy
        facts.frontmost = nil
        facts.logBytes = nil
        let report = Doctor.report(facts)
        #expect(try check(report, "Frontmost").detail == "none (no app is frontmost)")
        #expect(try check(report, "Log").detail == "/tmp/perch.log (not yet created)")
    }

    @Test func jsonCarriesTheVerdict() throws {
        var facts = Self.healthy
        facts.accessibility = false
        let outcome = Doctor.report(facts).outcome(json: true)
        #expect(outcome.exitCode == CLIKit.DoctorReport.failureExitCode)
        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(outcome.stdout.utf8)) as? [String: Any])
        #expect(object["ok"] as? Bool == false)
        #expect(object["title"] as? String == "perch doctor")
    }
}
