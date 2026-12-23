import PerchCore

/// The config that `text` decodes to. Text that is not TOML stops the run.
func decoded(_ text: String) -> PerchConfig {
    PerchConfig.file.load(text: text).root!
}
