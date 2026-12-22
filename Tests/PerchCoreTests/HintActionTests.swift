import CoreGraphics
import Testing
import PerchCore

/// The one mapping from held modifiers to an action, which hint mode, the
/// search modes and the modifier badge all read.
struct HintActionTests {

    /// Every combination of Cmd, Alt and Shift. The precedence is
    /// Cmd+Shift > Cmd > Alt > Shift > none.
    @Test(arguments: [
        ([], .press),
        (.maskShift, .rightClick),
        (.maskAlternate, .focus),
        ([.maskAlternate, .maskShift], .focus),
        (.maskCommand, .copyTitle),
        ([.maskCommand, .maskAlternate], .copyTitle),
        ([.maskCommand, .maskShift], .pressContinuous),
        ([.maskCommand, .maskAlternate, .maskShift], .pressContinuous),
    ] as [(CGEventFlags, HintAction)])
    func modifiersSelectTheAction(_ flags: CGEventFlags, _ want: HintAction) {
        #expect(HintAction(flags: flags) == want)
        // The flags of a real key event also carry bits that select nothing.
        #expect(HintAction(flags: flags.union([.maskNonCoalesced, .maskAlphaShift])) == want)
    }
}
