import Testing
@testable import PerchCore

struct LiveConfigTests {

    private let file = PerchConfig.parse("""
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
}
