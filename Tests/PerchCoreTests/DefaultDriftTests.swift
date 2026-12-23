import ConfigSchema
import Testing
@testable import PerchCore

/// `PerchConfig.default` is the one source of the defaults: the seed of the
/// decode, and the `default` that the editor shows for each key.
struct DefaultDriftTests {

    @Test func aFileThatSetsNothingIsTheDefault() {
        #expect(decoded("") == .default)
    }

    /// Setting a key to the default that the schema shows for it changes nothing.
    @Test func everyDefaultTheSchemaShowsIsTheOneInUse() {
        for section in PerchConfig.configSpec.sections {
            for field in section.fields {
                guard let shown = field.def else { continue }
                #expect(decoded("[\(section.header)]\n\(field.key) = \(toml(shown))") == .default,
                        "\(section.header).\(field.key)")
            }
        }
    }

    /// The seed of a palette is a value of its own, with no place in
    /// `PerchConfig.default`.
    @Test func everyDefaultThatThePaletteTableNamesIsTheOneInUse() {
        #expect(decoded("""
            [overlay.themes.mine]
            pill-bg = "black"
            accent = "white"
            text = "white"
            miss = "#ef4444"
            pill-bg-alpha = 0.55
            font = "mono"
            """) == decoded("[overlay.themes.mine]"))
    }

    private func toml(_ value: ConfigSchema.DefaultValue) -> String {
        switch value {
        case .string(let text): "\"\(text)\""
        case .int(let number): "\(number)"
        case .number(let number): "\(number)"
        case .bool(let flag): "\(flag)"
        case .stringArray(let texts): "\(texts)"
        }
    }
}
