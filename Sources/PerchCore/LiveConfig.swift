import Foundation

/// The config that the daemon runs on: config.toml, with the theme of
/// `overlay --theme` on top while that override is set. The file's own values
/// stay private, so that no mode can be given a config without the override.
public struct LiveConfig: Sendable {
    public private(set) var config: PerchConfig
    /// The name as it was given, also when no theme has it.
    public private(set) var themeOverride: String?
    private let file: PerchConfig

    /// A reload starts from a new value, which has no override: the theme
    /// that was just saved must show.
    public init(file: PerchConfig) {
        self.file = file
        self.config = file
    }

    /// An empty name clears the override. A name that no theme has is logged,
    /// and the theme of the file applies.
    public mutating func overrideTheme(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        themeOverride = name.isEmpty ? nil : name
        config = file
        guard !name.isEmpty else { return }
        switch ThemeSelection(name, customPalettes: file.overlay.customPalettes) {
        case .builtin(let builtin):
            config = file.withTheme(builtin, customName: nil)
        case .custom(let custom):
            config = file.withTheme("system", customName: custom)
        case .unknown(let hint):
            log.line("controller: --theme=\"\(name)\" — no matching "
                     + "built-in or [overlay.themes.\(name)] palette; "
                     + "ignoring" + (hint.map { " (\($0))" } ?? ""))
        }
    }
}
