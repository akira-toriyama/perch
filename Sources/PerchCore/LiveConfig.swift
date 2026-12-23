import ConfigSchema
import Foundation

/// The config that the daemon runs on: config.toml, with the theme of
/// `overlay --theme` on top while that override is set. The file's own values
/// stay private, so that no mode can be given a config without the override.
public struct LiveConfig: Sendable {
    public private(set) var config: PerchConfig
    /// The name as it was given, also when no theme has it.
    public private(set) var themeOverride: String?
    private let file: PerchConfig

    public init(file: PerchConfig) {
        self.file = file
        self.config = file
    }

    /// The config to start with. A file that cannot be read, or is not TOML, is
    /// refused as a whole, and there is nothing else to run on than the defaults.
    public init(reading file: ConfigFile<PerchConfig>) {
        let config = Self.read(file)
        if config == nil {
            log.line("config: running on the defaults until the file is fixed")
        }
        self.init(file: config ?? file.seed)
    }

    /// Read the file again. The theme override ends, so that the theme that was
    /// just saved shows. A refused file changes nothing, and the answer is false.
    public mutating func reload(_ file: ConfigFile<PerchConfig>) -> Bool {
        guard let config = Self.read(file) else {
            log.line("config: keeping the settings in use until the file is fixed")
            return false
        }
        self = LiveConfig(file: config)
        return true
    }

    /// The config in `file`, nil when it is refused. The log gets one line for
    /// each thing the user should know.
    private static func read(_ file: ConfigFile<PerchConfig>) -> PerchConfig? {
        let load = file.load()
        for line in load.messages + (load.root?.notes ?? []) {
            log.line("config: \(line)")
        }
        return load.root
    }

    /// An empty name clears the override. A name that no theme has is logged,
    /// and the theme of the file applies.
    public mutating func overrideTheme(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        themeOverride = name.isEmpty ? nil : name
        config = file
        guard !name.isEmpty else { return }
        let selection = ThemeSelection(name, customPalettes: file.overlay.customPalettes)
        if let themed = file.withTheme(selection) {
            config = themed
        } else if case .unknown(let hint) = selection {
            log.line("controller: --theme=\"\(name)\" — no matching "
                     + "built-in or [overlay.themes.\(name)] palette; "
                     + "ignoring" + (hint.map { " (\($0))" } ?? ""))
        }
    }
}
