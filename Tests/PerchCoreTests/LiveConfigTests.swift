import ConfigSchema
import Foundation
import Testing
@testable import PerchCore

struct LiveConfigTests {

    private let file = decoded("""
        [overlay]
        theme = "terminal"
        font-size = 20

        [overlay.themes.mine]
        accent = "#ff8800"
        """)

    @Test func theOverrideIsInTheConfigThatEveryModeReads() {
        var live = LiveConfig(file: file)
        #expect(live.config.overlay.theme == "terminal")
        live.overrideTheme(" Dracula ")
        #expect(live.themeOverride == "dracula")
        #expect(live.config.overlay.theme == "dracula")
        #expect(live.config.overlay.fontSize == 20)
        live.overrideTheme("mine")
        #expect(live.config.overlay.customThemeName == "mine")
    }

    @Test(arguments: ["", "  ", "no-such-theme"])
    func withoutAThemeOfThatNameTheFileApplies(_ name: String) {
        var live = LiveConfig(file: file)
        live.overrideTheme("mine")
        live.overrideTheme(name)
        #expect(live.config.overlay.theme == "terminal")
        #expect(live.config.overlay.customThemeName == nil)
        #expect((live.themeOverride == nil) == (name != "no-such-theme"))
    }

    // MARK: - reading the file

    /// A config.toml in a directory of its own, without one until it is written.
    private struct Home {
        let file: ConfigFile<PerchConfig>

        init() throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("perch-tests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            file = ConfigFile(directory.appendingPathComponent("config.toml").path,
                              seed: .default, spec: PerchConfig.configSpec)
        }

        func write(_ text: String) throws {
            try text.write(toFile: file.path, atomically: true, encoding: .utf8)
        }

        func remove() throws {
            try FileManager.default.removeItem(atPath: file.path)
        }
    }

    @Test func withoutAFileTheDefaultsApply() throws {
        #expect(LiveConfig(reading: try Home().file).config == .default)
    }

    @Test func aRefusedFileAtTheStartLeavesTheDefaults() throws {
        let home = try Home()
        try home.write("[grid]\ncols = 20\n[overlay\n")
        #expect(LiveConfig(reading: home.file).config == .default)
    }

    @Test func aReloadTakesTheFileAndEndsTheOverride() throws {
        let home = try Home()
        try home.write("[grid]\ncols = 20")
        var live = LiveConfig(reading: home.file)
        live.overrideTheme("dracula")
        try home.write("[grid]\ncols = 24")
        let taken = live.reload(home.file)
        #expect(taken)
        #expect(live.config == decoded("[grid]\ncols = 24"))
        #expect(live.themeOverride == nil)
    }

    /// An editor can save a file half written. The user goes on with what they
    /// had, the theme of `overlay --theme` included.
    @Test func aRefusedReloadChangesNothing() throws {
        let home = try Home()
        try home.write("[grid]\ncols = 20")
        var live = LiveConfig(reading: home.file)
        live.overrideTheme("dracula")
        let before = live.config
        try home.write("[grid]\ncols = 24\n[overlay\n")
        let taken = live.reload(home.file)
        #expect(!taken)
        #expect(live.config == before)
        #expect(live.themeOverride == "dracula")
    }

    /// No file is not a refused file: the user removed their settings.
    @Test func aReloadWithoutAFileReturnsToTheDefaults() throws {
        let home = try Home()
        try home.write("[grid]\ncols = 20")
        var live = LiveConfig(reading: home.file)
        try home.remove()
        let taken = live.reload(home.file)
        #expect(taken)
        #expect(live.config == .default)
    }
}
