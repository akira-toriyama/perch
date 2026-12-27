// The search modes: `--search`, `--menu`, `--windows` and `--emoji`. The user
// names a target by typing part of its title, and picks a match by its digit.
//
// Hint mode's labels run out in an app with thousands of clickables (Xcode,
// Logic), before the user finds the one they want. Here only what matches the
// query gets a pill, nine at most.
//
// `SearchKeys` in Core decides what each key does.

import CoreGraphics
import PerchCore
import ThemeKitUI

/// Where the matches go. The query is at the top of the display either way.
public enum SearchRenderMode: Sendable {
    /// Each on its element, for `overlay --search`.
    case pillsOverElements
    /// In a list under the query, for elements that have no place on the
    /// screen: a menu item has no frame until macOS opens its menu.
    case verticalList
}

@MainActor
public final class SearchMode: ModeSession {

    public let name = "search"
    // No peek key: a query may hold a space.
    public let tap: ModeKeyTap<SearchKeys>
    public let onEnd: (any ModeSession) -> Void

    private let sound: SoundPlayer?
    private let onResolve: (UIElement, HintAction) -> Void

    private let look: SearchLook
    private let renderMode: SearchRenderMode
    /// The display with the focused window. One panel is enough: every element
    /// that `--search` finds is on that display (`AXUIElementSource` leaves out
    /// the rest of the window).
    private let display: OverlayArea
    private let shell: OverlayShell<SearchView?>

    /// `elements` are the candidates for the whole session: reading them
    /// again on each key would be slow and would change their ids.
    public init(
        elements: [UIElement],
        config: PerchConfig,
        renderMode: SearchRenderMode,
        sound: SoundPlayer?,
        onResolve: @escaping (UIElement, HintAction) -> Void,
        onEnd: @escaping (any ModeSession) -> Void
    ) {
        self.tap = ModeKeyTap(
            SearchKeys(elements: elements, synonyms: config.search.synonyms),
            cancelKey: config.hotkey.cancel)
        self.sound = sound
        self.onResolve = onResolve
        self.onEnd = onEnd
        look = SearchLook(config.overlay)
        self.renderMode = renderMode
        display = OverlayCoords.focusedDisplay() ?? OverlayArea(appKitFrame: .zero, primaryHeight: 0)
        shell = OverlayShell(rootView: nil)
        log.line("search: \(elements.count) elements")
    }

    public func open() {
        refresh()
        shell.show(at: display.appKitFrame)
        sound?.playActivate()
    }

    public func close() {
        shell.hide()
    }

    public func perform(_ action: SearchKeys.Action) {
        switch action {
        case .refresh:
            refresh()
        case .pick(let element, let action):
            sound?.playMatch()
            // Cmd+Shift enters the mode again.
            if action == .pressContinuous { makeWay() } else { end() }
            onResolve(element, action)
        }
    }

    private func refresh() {
        shell.rootView = SearchView(
            look: look, query: tap.vocabulary.query, matches: tap.vocabulary.matches,
            renderMode: renderMode, display: display)
    }
}
