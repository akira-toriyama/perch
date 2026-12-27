/// The text that `overlay --menu` shows for a menu item, made from what AX
/// reports of it.
public enum MenuItemText {
    /// The bits of `AXMenuItemCmdModifiers`. They are those of
    /// `AXMenuItemModifiers` in HIServices, which Core cannot import;
    /// `MenuModifierBitsTests` holds the two together.
    ///
    /// Command is the odd one: an item has it unless `noCommand` is set, so 0
    /// is ⌘ alone.
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let shift = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let control = Modifiers(rawValue: 1 << 2)
        public static let noCommand = Modifiers(rawValue: 1 << 3)
        /// fn (🌐). HIServices has no name for this bit: AX sets it for an item
        /// with `NSEvent.ModifierFlags.function` (measured on macOS 26.5).
        public static let function = Modifiers(rawValue: 1 << 4)
    }

    /// The path of the node `title` below `parent`: `"File > Save As…"`. A node
    /// without a title, such as the AXMenu between a menu and its items, adds
    /// no segment.
    public static func path(of title: String, below parent: String) -> String {
        if title.isEmpty { return parent }
        return parent.isEmpty ? title : "\(parent) > \(title)"
    }

    /// The shortcut in the order in which a menu writes it: `⌃⌥⇧⌘🌐`, then the key.
    /// `char` is `AXMenuItemCmdChar`.
    public static func shortcut(char: String, modifiers: Modifiers) -> String {
        var glyphs = ""
        if modifiers.contains(.control) { glyphs += "⌃" }
        if modifiers.contains(.option) { glyphs += "⌥" }
        if modifiers.contains(.shift) { glyphs += "⇧" }
        if !modifiers.contains(.noCommand) { glyphs += "⌘" }
        // U+FE0E draws the globe in the colour of the text, not as an emoji.
        if modifiers.contains(.function) { glyphs += "🌐\u{FE0E}" }
        return glyphs + char.uppercased()
    }
}
