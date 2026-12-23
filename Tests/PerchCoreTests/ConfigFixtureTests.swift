import Foundation
import Testing
@testable import PerchCore

/// What a whole config.toml decodes to, and what the log says about it. Each
/// file of `Tests/Fixtures/config` has a `.txt` beside it with the answer, so a
/// change of the decode shows in the diff of that file, key by key.
///
/// To accept a change, write the answers again and read the diff:
/// `PERCH_WRITE_FIXTURES=1 swift test --filter ConfigFixtureTests`.
@Suite struct ConfigFixtureTests {

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // Tests/PerchCoreTests
        .deletingLastPathComponent()   // Tests
        .appendingPathComponent("Fixtures/config")

    // bite-exempt: pins the decode as it is, for the change of it to be read as a diff
    @Test(arguments: [
        "every-key.toml", "below-range.toml", "above-range.toml", "wrong-type.toml",
        "unknown-names.toml", "spellings.toml", "special.toml", "not-toml.broken",
    ])
    func decodesAsWritten(_ name: String) throws {
        let file = Self.fixtures.appendingPathComponent(name)
        let answer = Self.answer(to: try String(contentsOf: file, encoding: .utf8))
        let expected = file.deletingPathExtension().appendingPathExtension("txt")
        if ProcessInfo.processInfo.environment["PERCH_WRITE_FIXTURES"] != nil {
            try answer.write(to: expected, atomically: true, encoding: .utf8)
        }
        #expect(answer == (try String(contentsOf: expected, encoding: .utf8)))
    }

    /// The lines of the log, then the config with one line for each value.
    private static func answer(to source: String) -> String {
        // `Spec.validate` walks dictionaries, so its order differs between runs.
        var log = PerchConfig.loadWarnings(source).sorted()
        let config = PerchConfig.parse(source, warn: { log.append($0) })
        return (log + [""] + lines(config, at: "")).joined(separator: "\n") + "\n"
    }

    /// `dump` with the path on every line and the entries of a dictionary in
    /// order, so that two runs give the same text.
    private static func lines(_ value: Any, at path: String) -> [String] {
        let mirror = Mirror(reflecting: value)
        func child(_ name: String, _ value: Any) -> [String] {
            lines(value, at: path.isEmpty ? name : "\(path).\(name)")
        }
        switch mirror.displayStyle {
        case .struct where !(value is any CustomStringConvertible):
            return mirror.children.flatMap { child($0.label ?? "", $0.value) }
        case .dictionary where !mirror.children.isEmpty:
            let entries = mirror.children.map { entry in
                let pair = Array(Mirror(reflecting: entry.value).children)
                return (name: "\"\(pair[0].value)\"", value: pair[1].value)
            }
            return entries.sorted { $0.name < $1.name }.flatMap { child($0.name, $0.value) }
        case .optional:
            return mirror.children.first.map { lines($0.value, at: path) } ?? ["\(path) = nil"]
        default:
            return ["\(path) = \(value)"]
        }
    }
}
