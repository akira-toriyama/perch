import CLIKit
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
        configPath: "/Users/me/.config/perch/config.toml",
        configSource: "[labels]\nalphabet = \"asdf\"\n",
        daemonRunning: true,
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
        facts.configSource = nil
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
        facts.configSource = "[overlay]\nbogus-key = 1\n"
        let config = try check(Doctor.report(facts), "Config")
        #expect(config.status == .fail)
        #expect(config.detail.contains("1 schema violation(s)"))

        facts.configSource = "[overlay\nbad"
        let unparseable = try check(Doctor.report(facts), "Config")
        #expect(unparseable.status == .fail)
        #expect(unparseable.detail.contains("does not parse"))
    }

    @Test func aStoppedDaemonIsAFact() throws {
        var facts = Self.healthy
        facts.daemonRunning = false
        let report = Doctor.report(facts)
        #expect(try check(report, "Daemon").status == .info)
        #expect(report.exitCode == CLIKit.ExitCode.ok)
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
