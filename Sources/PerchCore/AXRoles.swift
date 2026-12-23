/// AX roles as perch spells them: without the `AX` prefix, in the config and in
/// `UIElement.role` alike.
public enum AXRoles {
    /// `"AXButton"` → `"Button"`. A role without the prefix stays as it is.
    public static func bare(_ raw: String) -> String {
        raw.hasPrefix("AX") ? String(raw.dropFirst(2)) : raw
    }

    /// The roles that regional mode labels (issue #34): containers that one
    /// selects rather than clicks. One set serves web areas too, because macOS
    /// reports `<article>`, `<section>` and `<aside>` with the same roles.
    public static let regionalRoles: Set<String> = [
        "Group",
        "Article",
        "Section",
        "SplitGroup",
        "ScrollArea",
        "Outline",
        "Image",
    ]
}
