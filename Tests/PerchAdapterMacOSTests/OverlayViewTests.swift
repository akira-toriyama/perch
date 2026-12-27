import AppKit
import PerchCore
import SwiftUI
import Testing

@testable import PerchAdapterMacOS

@MainActor
struct OverlayViewTests {
    /// Also when the last one hides in the same turn of the run loop, as one mode
    /// that makes way for the next does.
    @Test func eachActivationHasLayersOfItsOwn() async throws {
        // No effects: sill gives pills that start to move a new layer by itself.
        let config = decoded("[overlay]\nblur-enabled = false\nanim-enabled = false")
        let onScreen = Hint(keys: "a", element: UIElement(
            id: "1", role: "Button", label: "", frame: CGRect(x: 20, y: 20, width: 10, height: 10)))
        func view(_ activation: Int) -> OverlayView {
            OverlayView(scene: OverlayScene(
                [onScreen], look: OverlayLook(config), effects: OverlayEffects(config, bundleID: nil),
                placement: .elementTopLeft, now: Date.timeIntervalSinceReferenceDate),
                activation: activation)
        }
        func leaves(_ layer: CALayer) -> [CALayer] {
            guard let sublayers = layer.sublayers, !sublayers.isEmpty else { return [layer] }
            return sublayers.flatMap(leaves)
        }
        let host = NSHostingView(rootView: view(1))
        let window = NSWindow(
            contentRect: NSRect(x: -90_000, y: -90_000, width: 100, height: 80),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        let first = leaves(try #require(host.layer))

        host.rootView = OverlayView(scene: nil, activation: 1)
        host.rootView = view(2)
        try await Task.sleep(for: .milliseconds(400))
        let kept = leaves(try #require(host.layer)).filter { layer in
            first.contains { $0 === layer }
        }
        #expect(kept.isEmpty)
    }
}
