import Testing
@testable import PerchCore

struct RendererWakeTests {

    /// The channels of a browser share its prefix, and Electron apps built with
    /// ToDesktop share the vendor's.
    @Test(arguments: [
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "org.chromium.Chromium",
        "com.microsoft.edgemac.Beta",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
    ])
    func aKnownPrefixMatches(_ bundleID: String) {
        #expect(RendererWake.isChromiumBundle(bundleID))
    }

    @Test(arguments: [
        "com.apple.Safari",
        "com.apple.calculator",
        "com.microsoft.Word",
        "com.microsoft.Excel",
        "com.google",
        "",
    ])
    func anythingElseDoesNot(_ bundleID: String) {
        #expect(!RendererWake.isChromiumBundle(bundleID))
    }
}
