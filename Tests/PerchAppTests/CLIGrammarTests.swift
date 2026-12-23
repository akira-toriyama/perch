import CLIKit
import ConfigSchema
import DaemonKit
import Foundation
import Testing
@testable import PerchApp
@testable import PerchCore

/// Whether a perch daemon may hold the lock on this host. A `.disabled(if:)`
/// trait evaluates its condition without a suite instance, so it lives here.
private func perchDaemonMayRun() -> Bool {
    (try? PerchApp.link.probe()) != .notRunning
}

/// perch's command line is one `CLIKit.Grammar` (`PerchCLI.grammar`). These
/// pin every route of it through `CLIKit.resolve` (pure — no handler runs,
/// nothing is posted to a daemon), the vocabulary it shares with the
/// daemon's control observer, and the handlers that need no daemon.
@Suite @MainActor struct CLIGrammarTests {

    let grammar = PerchCLI.grammar(version: "9.9.9")

    func resolve(_ argv: String...) -> Result<CLIKit.Resolution, CLIKit.UsageError> {
        CLIKit.resolve(argv, grammar)
    }

    func run(_ domain: String, _ verb: String,
             _ flags: [String: [String]]) -> Result<CLIKit.Resolution, CLIKit.UsageError> {
        .success(.run(CLIKit.Invocation(domain: domain, verb: verb, flags: flags)))
    }

    // MARK: - routes

    @Test func theDomainsAreOverlayDaemonConfigAx() {
        #expect(grammar.domains.map(\.name) == ["overlay", "daemon", "config", "ax"])
    }

    @Test func everyVerbResolvesAlone() {
        for domain in grammar.domains {
            for verb in domain.verbs {
                #expect(CLIKit.resolve([domain.name, verb.flag], grammar)
                        == run(domain.name, verb.flag, [verb.flag: []]),
                        "\(domain.name) \(verb.flag)")
            }
        }
    }

    @Test func bareRunsTheAgent() {
        #expect(resolve() == .success(.bare))
    }

    @Test func themeIsAStandaloneModifierEveryOverlayVerbTakes() {
        #expect(resolve("overlay", "--theme", "dracula")
                == run("overlay", "--theme", ["--theme": ["dracula"]]))
        for mode in PerchCLI.overlayModes {
            #expect(resolve("overlay", mode.command.verb, "--theme", "dracula")
                    == run("overlay", mode.command.verb,
                           [mode.command.verb: [], "--theme": ["dracula"]]),
                    "\(mode.command.verb)")
        }
    }

    /// `--theme ''` clears the override and a `-`-leading name is a value:
    /// CLIKit takes the value by arity, verbatim.
    @Test func themeTakesItsValueVerbatim() {
        #expect(resolve("overlay", "--theme", "") == run("overlay", "--theme", ["--theme": [""]]))
        #expect(resolve("overlay", "--activate", "--theme", "-dark")
                == run("overlay", "--activate", ["--activate": [], "--theme": ["-dark"]]))
    }

    @Test func doctorTakesJSON() {
        #expect(resolve("config", "--doctor", "--json")
                == run("config", "--doctor", ["--doctor": [], "--json": []]))
    }

    // MARK: - usage errors (exit 2)

    @Test func usageErrors() {
        #expect(resolve("--grid") == .failure(.flagBeforeDomain("--grid")))
        #expect(resolve("--foo") == .failure(.unknownFlag("--foo", domain: nil, suggestion: nil)))
        #expect(resolve("overlay") == .failure(.missingVerb(domain: "overlay")))
        #expect(resolve("overlay", "--grid", "--search")
                == .failure(.incompatibleVerbs(["--grid", "--search"], domain: "overlay")))
        #expect(resolve("overlay", "--theme")
                == .failure(.missingValue(flag: "--theme", domain: "overlay", expected: 1, got: 0)))
        #expect(resolve("daemon", "--reload", "--theme", "x")
                == .failure(.unknownFlag("--theme", domain: "daemon", suggestion: nil)))
        #expect(resolve("daemon", "--reload", "--reload")
                == .failure(.duplicateFlag("--reload", domain: "daemon")))
        #expect(resolve("config", "--validate", "--json")
                == .failure(.notApplicable(modifier: "--json", verb: "--validate", domain: "config")))
        #expect(resolve("confg", "--doctor")
                == .failure(.unknownDomain("confg", suggestion: "config")))
    }

    @Test func aUsageErrorExitsTwoWithOnePerchLine() throws {
        let outcome = try #require(CLIKit.dispatch(["overlay", "--grid", "--search"], grammar))
        #expect(outcome.exitCode == CLIKit.ExitCode.usage)
        #expect(outcome.stdout.isEmpty)
        #expect(outcome.stderr.hasPrefix("perch: "))
        #expect(outcome.stderr.filter { $0 == "\n" }.count == 1)
    }

    // MARK: - help and version

    @Test func versionPrintsTheGrammarVersion() {
        #expect(CLIKit.dispatch(["--version"], grammar) == .ok("perch 9.9.9"))
        #expect(CLIKit.dispatch(["-V"], grammar) == .ok("perch 9.9.9"))
    }

    @Test func helpListsEveryVerbAndTheEnvironment() throws {
        let help = try #require(CLIKit.dispatch(["--help"], grammar))
        #expect(help.exitCode == CLIKit.ExitCode.ok)
        for domain in grammar.domains {
            for verb in domain.verbs {
                #expect(help.stdout.contains("perch \(domain.name) \(verb.flag)"),
                        "help lacks \(domain.name) \(verb.flag)")
            }
        }
        #expect(help.stdout.contains("perch overlay --theme NAME"))
        #expect(help.stdout.contains("PERCH_DEBUG"))
    }

    @Test func eachDomainHasItsOwnHelp() throws {
        for domain in grammar.domains {
            let help = try #require(CLIKit.dispatch([domain.name, "--help"], grammar))
            #expect(help.exitCode == CLIKit.ExitCode.ok)
            #expect(help.stdout.contains("perch \(domain.name) \(domain.verbs[0].flag)"))
        }
    }

    /// The README's CLI table names every verb the grammar holds, so a verb
    /// added to the table without a README line fails here.
    @Test func theReadmeNamesEveryVerb() throws {
        let readme = try String(contentsOf: repoRoot.appendingPathComponent("README.md"), encoding: .utf8)
        for domain in grammar.domains {
            for verb in domain.verbs {
                #expect(readme.contains("`perch \(domain.name) \(verb.flag)"),
                        "README lacks `perch \(domain.name) \(verb.flag)`")
            }
        }
        #expect(readme.contains("`perch overlay --theme NAME"))
    }

    // MARK: - the vocabulary shared with the daemon

    /// Every command the daemon's control observer handles is reachable from
    /// exactly one CLI verb, spelled `--<wire>`.
    @Test func everyControlCommandIsExactlyOneVerb() {
        let verbs = grammar.domains.flatMap { d in d.verbs.map { (d.name, $0.flag) } }
        for command in ControlCommand.allCases {
            let homes = verbs.filter { $0.1 == command.verb }
            #expect(homes.count == 1, "\(command) is the verb of \(homes.count) domains")
            #expect(homes.allSatisfy { $0.0 == "overlay" || $0.0 == "daemon" })
        }
        #expect(PerchCLI.overlayModes.map(\.command.verb)
                == grammar.domains.first { $0.name == "overlay" }?.verbs.map(\.flag))
    }

    /// A verb with `--theme` is one notification (`ControlRequest` says why).
    @Test func aRequestIsOneMessageAndReadsBackTheSame() throws {
        for theme in [nil, "dracula", ""] {
            for command in ControlCommand.allCases {
                let request = ControlRequest(command, theme: theme)
                let message = try #require(request.message)
                #expect(message.command == command.rawValue)
                #expect(ControlRequest(message) == request)
            }
        }
        #expect(ControlRequest(nil).message == nil)
    }

    /// FROZEN wire, both ways: an older CLI posts the theme as a command of
    /// its own, and an older daemon reads it from there.
    @Test func themeAloneIsAWireCommand() {
        for (name, wire) in [("dracula", "theme:dracula"), ("", "theme:")] {
            let request = ControlRequest(nil, theme: name)
            #expect(request.message == DaemonLink.Message(command: wire))
            #expect(ControlRequest(DaemonLink.Message(command: wire)) == request)
        }
        #expect(ControlRequest(DaemonLink.Message(command: "from-the-future")) == nil)
    }

    /// The link's strings are FROZEN wire: an older CLI posts on this name
    /// and reads this status file.
    @Test func theLinkKeepsTheFrozenNames() {
        #expect(PerchApp.link.app == "perch")
        #expect(PerchApp.link.controlName == "com.perch.app.control")
        #expect(PerchApp.link.statusPath == "/tmp/perch.status")
        #expect(PerchApp.link.lockPath == "/tmp/perch.lock")
    }

    /// Every verb that needs the daemon refuses with exit 3 and the family's
    /// message when no process holds the lock — before posting anything.
    /// Skipped where a perch daemon runs (`daemon --quit` would stop it).
    @Test(.disabled(if: perchDaemonMayRun(), "a perch daemon may be running on this host"))
    func everyDaemonVerbRefusesWithoutADaemon() {
        let refused = CLIKit.Outcome.fail(
            CLIKit.ExitCode.daemonNotRunning,
            "perch: no daemon running — start it with `perch` (or `PERCH_DEBUG=1 perch`) first")
        var argvs = [["daemon", "--reload"], ["daemon", "--quit"], ["daemon", "--show"],
                     ["overlay", "--theme", "dracula"]]
        argvs += PerchCLI.overlayModes.map { ["overlay", $0.command.verb] }
        for argv in argvs {
            #expect(CLIKit.dispatch(argv, grammar) == refused, "\(argv)")
        }
    }

    // MARK: - handlers that need no daemon

    @Test func emitSchemaPrintsTheSchemaByteForByte() {
        #expect(CLIKit.dispatch(["config", "--emit-schema"], grammar)
                == CLIKit.Outcome(exitCode: CLIKit.ExitCode.ok, stdout: PerchConfig.file.spec.jsonSchema()))
    }

    private func validate(_ text: String) -> CLIKit.Outcome {
        PerchCLI.validation(of: PerchConfig.file.load(text: text))
    }

    @Test func validateSummarisesAValidConfigOnStdout() {
        #expect(validate("") == .ok("perch: loaded hotkey=shift+space, "
                                    + "alphabet=\"\(PerchConfig.defaultAlphabet)\", "
                                    + "\(PerchConfig.defaultRoles.count) role(s)"))
    }

    @Test func validateSaysThatThereIsNoFile() {
        let missing = ConfigFile("/nonexistent/config.toml", seed: .default, spec: PerchConfig.configSpec)
        let outcome = PerchCLI.validation(of: missing.load())
        #expect(outcome.exitCode == CLIKit.ExitCode.ok)
        #expect(outcome.stdout.hasPrefix(
            "perch: no file at /nonexistent/config.toml: every setting has its default\nperch: loaded "))
    }

    @Test func validatePassesTheShippedTemplate() throws {
        let template = try String(contentsOf: repoRoot.appendingPathComponent("config.toml"), encoding: .utf8)
        #expect(validate(template).exitCode == CLIKit.ExitCode.ok)
    }

    /// What the daemon uses as it is written is no reason to fail.
    @Test func validatePassesASettingThatOnlyHasANote() {
        let outcome = validate("[overlay.effect]\nnarrow = \"confetti\"")
        #expect(outcome.exitCode == CLIKit.ExitCode.ok)
        #expect(outcome.stdout.hasPrefix("perch: overlay.effect.narrow: "))
    }

    /// Exit 1, every reason on stderr and nothing on stdout.
    @Test(arguments: [
        ("[overlay]\nbogus-key = 1", "perch: overlay.bogus-key (config.toml:2:1): "),
        ("[overlya]\nfont-size = 20", "perch: overlya (config.toml:1:1): "),
        ("[overlya]", "perch: overlya (config.toml:1:1): "),
        ("[overlay\nbad", "perch: not valid TOML (config.toml:1), so nothing in it is used: "),
    ])
    func validateFailsWithExitOne(_ text: String, _ opening: String) {
        let outcome = validate(text)
        #expect(outcome.exitCode == 1)
        #expect(outcome.stdout.isEmpty)
        #expect(outcome.stderr.hasPrefix(opening), "\(outcome.stderr)")
        #expect(outcome.stderr.filter { $0 == "\n" }.count == 1)
    }
}

/// The repository root, found from this file's path.
let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // Tests/PerchAppTests
    .deletingLastPathComponent()   // Tests
    .deletingLastPathComponent()   // <repo root>
