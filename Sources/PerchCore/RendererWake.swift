/// The apps whose renderer is known to hide its AX tree until a client sets
/// `AXEnhancedUserInterface`.
public enum RendererWake {
    /// Bundle-id prefixes of Chromium browsers and Electron apps. The list is
    /// not complete. A new app needs one more line here and nothing else.
    ///
    /// Do not add Microsoft Office: it has no web area to gain, and typing in
    /// it slows down under the attribute.
    public static let chromiumPrefixes: [String] = [
        // Chromium browsers
        "com.google.Chrome",
        "com.microsoft.edgemac",
        "org.chromium",
        "com.brave.Browser",
        "company.thebrowser.Browser",   // Arc
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        // Electron apps
        "com.microsoft.VSCode",
        "com.todesktop.",                // Cursor, others
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.figma.Desktop",
        "com.spotify.client",
        "com.notion.id",
    ]

    public static func isChromiumBundle(_ bundleID: String) -> Bool {
        chromiumPrefixes.contains { bundleID.hasPrefix($0) }
    }
}
