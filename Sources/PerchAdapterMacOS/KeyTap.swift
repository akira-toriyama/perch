// Session-level CGEventTap for keyDown capture during hint mode.
//
// Why a tap and not `NSEvent.addLocalMonitorForEvents`: perch runs
// as an accessory app that *never takes focus* — taking focus would
// move the user's frontmost window out from under them, exactly the
// problem this module fixes (overlay shows, user presses a label,
// the AXPress lands while their cursor / typing context stays put).
// Local NSEvent monitors only fire for events delivered to our app,
// which they aren't when we're not active. A CGEventTap sees every
// keyDown system-wide and lets us swallow the ones we consume
// (return `nil` from the callback) so the underlying app doesn't
// receive a stray "a" / "s" while the user is resolving a label.
//
// The tap is install/uninstalled per overlay show — perch is not a
// long-lived keyboard interceptor.

import AppKit
import CoreGraphics
import Foundation
import PerchCore

/// What a mode does with the keyboard's events. `keyDown` and `keyUp` return
/// whether the event reaches the app; nil means that every event of that kind
/// does. `modifiers` only watches: a held modifier always reaches the app, or
/// Cmd-Tab would stop working while a mode is up.
struct KeyHandlers: Sendable {
    var keyDown: @Sendable (KeyPress) -> Bool
    var keyUp: (@Sendable (CGKeyCode) -> Bool)?
    var modifiers: (@Sendable (CGEventFlags) -> Void)?
}

/// Where the key events come from: `KeyTap`, or a stand-in in a test.
protocol KeyEventSource: AnyObject, Sendable {
    /// False when the source cannot deliver events.
    func install(_ handlers: KeyHandlers) -> Bool
    func uninstall()
}

final class KeyTap: KeyEventSource, @unchecked Sendable {

    var handlers: KeyHandlers?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let answersLater: Bool
    private let send: (CGEvent) -> Void

    /// With `answersLater`, a keyDown is swallowed, and its handler runs when
    /// the callback has returned. A mode that holds a mouse button needs
    /// this: when the button is released before the callback of a key with a
    /// modifier returns, it stays down in the combined session state until
    /// the next release, whichever thread posts it (macOS 26.5, measured on
    /// 2026-12-22). `send` then posts the key when the handler gives it to
    /// the app. Only an answer that ends the mode may give it, or this tap
    /// would get the key again.
    init(
        answersLater: Bool = false,
        send: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        self.answersLater = answersLater
        self.send = send
    }

    deinit { uninstall() }

    /// Does nothing when the tap is already installed. Creating it fails
    /// without the Accessibility grant.
    func install(_ handlers: KeyHandlers) -> Bool {
        guard tap == nil else { return true }
        self.handlers = handlers

        var types: [CGEventType] = [.keyDown]
        if handlers.keyUp != nil { types.append(.keyUp) }
        if handlers.modifiers != nil { types.append(.flagsChanged) }
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<KeyTap>.fromOpaque(userInfo).takeUnretainedValue()
                return tap.reachesApp(type, event) ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: userInfo
        ) else {
            log.line("keytap: tapCreate failed (missing Accessibility?)")
            return false
        }

        tap = port
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
        runLoopSource = src
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func reachesApp(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // The system disables a tap that answers too slowly. Left like
            // that, the overlay would stay up and hear no key.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return true
        case .keyDown:
            guard answersLater, let key = event.copy() else {
                return handlers?.keyDown(KeyPress(event)) ?? true
            }
            nonisolated(unsafe) let held = key
            DispatchQueue.main.async {
                // No handlers: a key before this one has ended the mode.
                if self.handlers?.keyDown(KeyPress(held)) ?? true { self.send(held) }
            }
            return false
        case .keyUp:
            let code = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            return handlers?.keyUp?(code) ?? true
        case .flagsChanged:
            handlers?.modifiers?(event.flags)
            return true
        default:
            return true
        }
    }

    func uninstall() {
        handlers = nil
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes)
            runLoopSource = nil
        }
        if let port = tap {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
            tap = nil
        }
    }
}

extension KeyPress {
    /// Reads a keyDown event. Main thread only: it asks AppKit for the
    /// current keyboard layout.
    init(_ event: CGEvent) {
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(
            maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        let typed = String(utf16CodeUnits: units, count: length).lowercased()
        // With no modifier held `typed` is already bare. Asking the layout
        // then would be wrong for an event that carries its own text, as a
        // text expander posts: its key code means nothing.
        let changesText: CGEventFlags =
            [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        let bare = event.flags.isDisjoint(with: changesText)
            ? nil
            : NSEvent(cgEvent: event)?.characters(byApplyingModifiers: [])
        self.init(
            code: CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags,
            typed: typed,
            bare: bare?.lowercased() ?? typed,
            time: CACurrentMediaTime())
    }
}
