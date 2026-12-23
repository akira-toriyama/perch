import ApplicationServices
import PerchCore
import Testing

/// `MenuItemText.Modifiers` repeats the bits of HIServices, which Core cannot
/// import.
struct MenuModifierBitsTests {

    @Test(arguments: [
        (MenuItemText.Modifiers.shift, AXMenuItemModifiers.shift),
        (.option, .option),
        (.control, .control),
        (.noCommand, .noCommand),
    ])
    func theBitsAreThoseOfAX(_ ours: MenuItemText.Modifiers, _ theirs: AXMenuItemModifiers) {
        #expect(ours.rawValue == Int(theirs.rawValue))
    }
}
