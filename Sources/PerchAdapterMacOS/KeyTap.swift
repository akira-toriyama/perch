// Session-level CGEventTap for the keys while a mode is up.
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
import Synchronization

/// What a mode does with the keyboard's events. A `Bool` says whether the
/// event reaches the app.
struct KeyHandlers: Sendable {
    /// `act` does what the key asks for. It can block: the press of a button
    /// that opens a modal alert comes back after 1.5 s (macOS 26.5, measured
    /// on 2026-12-23). What the user types into the alert meanwhile waits only
    /// when the app is to get the key before it.
    var keyDown: @MainActor @Sendable (KeyPress) -> (reachesApp: Bool, act: () -> Void)
    /// The one key whose release the mode answers too. Every other release
    /// reaches the app.
    var release: (key: CGKeyCode, reachesApp: @MainActor @Sendable () -> Bool)?
    /// Only watches: a held modifier always reaches the app, or Cmd-Tab would
    /// stop working while a mode is up.
    var modifiers: (@MainActor @Sendable (CGEventFlags) -> Void)?
    /// The source has given up on the mode, which must end. The keys that it
    /// held are gone.
    var gaveUp: @MainActor @Sendable () -> Void
}

/// Where the key events come from: `KeyTap`, or a stand-in in a test.
@MainActor
protocol KeyEventSource: AnyObject {
    /// False when the source cannot deliver events.
    func install(_ handlers: KeyHandlers) -> Bool
    /// Answer no key from now on, and give none to the app either, until
    /// `uninstall()`. The keys of that time are for the mode that comes next.
    func hold()
    /// What `hold()` has kept goes to the mode that is up by then, or to the
    /// app when there is none.
    func uninstall()
}

/// Swallows a key on its own thread, and lets the mode answer it later on the
/// main thread. A key that the mode gives to the app is posted again.
///
/// The callback never waits for the main thread. macOS turns a tap off that
/// does not answer for about a second, and gives the key to the app, so a
/// main thread that is busy (the first pill to be drawn compiles a shader for
/// seconds) would leak what the user types.
///
/// The mode answers only after the callback has returned. A mouse event that
/// is posted before that goes wrong (macOS 26.5, measured on 2026-12-22): the
/// app does not get the press of a click, and a button released with a
/// modifier held stays down in the combined session state.
@MainActor
final class KeyTap: KeyEventSource {

    /// A key that the tap has swallowed and the mode has not answered yet.
    struct Held: @unchecked Sendable {
        /// A copy, which only the main thread reads.
        let event: CGEvent
        let isRelease: Bool
        let isRepeat: Bool
        let code: CGKeyCode
        let time: TimeInterval
    }

    private struct Sent: Equatable {
        let code: CGKeyCode
        let isRelease: Bool
    }

    private struct State: @unchecked Sendable {
        var port: CFMachPort?
        /// Nil when the mode has ended.
        var handlers: KeyHandlers?
        /// In the order they were typed. A key that the app gets stays here
        /// until it is sent.
        var held: [Held] = []
        /// What the tap has posted again and not seen yet. What is typed
        /// meanwhile would overtake it.
        ///
        /// This is also how the tap knows its own keys. A mark in the event
        /// would not do: the one field for it, `eventSourceUserData`, takes a
        /// value only once, so a key that chord has marked keeps chord's (macOS
        /// 26.5, measured on 2026-12-24). The tap of another mode takes these
        /// keys: when that mode is up by then, they are for it.
        var sent: [Sent] = []
        /// The keys whose press the tap has taken, until their release. True
        /// when the tap has posted the press again.
        ///
        /// A release has to go the way of its press. When one of the two is
        /// posted again and the other is not, a hotkey does nothing the next
        /// time that it is pressed (macOS 26.5, measured on 2026-12-23). The
        /// press of the hotkey that entered the mode never came through here.
        var pressed: [CGKeyCode: Bool] = [:]
        /// Between two modes, see `hold()`.
        var isHolding = false
        /// The main thread was away for too long. The app gets every key from
        /// then on, and the mode ends when the main thread is back.
        var gaveUp = false

        mutating func givesUp(at now: TimeInterval) -> Bool {
            if !gaveUp, let oldest = held.first, now - oldest.time > KeyTap.patience {
                gaveUp = true
                log.line("keytap: no answer for \(Int(KeyTap.patience)) s — "
                    + "the keys go to the app, and the mode will end")
            }
            return gaveUp
        }
    }

    /// How long the oldest key waits for its answer. macOS would take the
    /// keyboard back from a tap whose callback hangs. This callback never
    /// does, so the tap has to let go by itself.
    nonisolated static let patience: TimeInterval = 5

    private nonisolated let state = Mutex(State())
    private nonisolated let clock: @Sendable () -> TimeInterval
    private let send: (CGEvent) -> Void
    /// Whether the app got the last press of each key that was answered here.
    private var answers: [CGKeyCode: Bool] = [:]

    init(
        clock: @escaping @Sendable () -> TimeInterval = { CACurrentMediaTime() },
        send: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        self.clock = clock
        self.send = send
    }

    var handlers: KeyHandlers? {
        get { state.withLock { $0.handlers } }
        set { state.withLock { $0.handlers = newValue } }
    }

    /// Does nothing when the tap is already installed. Creating it fails
    /// without the Accessibility grant.
    func install(_ handlers: KeyHandlers) -> Bool {
        guard state.withLock({ $0.port == nil }) else { return true }

        var types: [CGEventType] = [.keyDown, .keyUp]
        if handlers.modifiers != nil { types.append(.flagsChanged) }
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        // `close` gives this up, after the last callback.
        let userInfo = Unmanaged.passRetained(self)

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: userInfo.toOpaque()
        ) else {
            userInfo.release()
            log.line("keytap: tapCreate failed (missing Accessibility?)")
            return false
        }

        state.withLock {
            $0.port = port
            $0.handlers = handlers
        }
        Self.current = self
        CFRunLoopAddSource(
            KeyTapThread.runLoop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CFRunLoopWakeUp(KeyTapThread.runLoop)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    /// Not written inside `install`, where it would belong to the main actor
    /// and trap on the thread of the tap.
    private nonisolated static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let tap = Unmanaged<KeyTap>.fromOpaque(userInfo).takeUnretainedValue()
        return tap.reachesApp(type, event) ? Unmanaged.passUnretained(event) : nil
    }

    /// What the callback answers, on the thread of the tap.
    nonisolated func reachesApp(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Left like that, the overlay would stay up and hear no key.
            let port = state.withLock { $0.handlers == nil ? nil : $0.port }
            if let port {
                CGEvent.tapEnable(tap: port, enable: true)
                let reason = type == .tapDisabledByTimeout ? "Timeout" : "UserInput"
                log.line("keytap: tapDisabledBy\(reason) — turned on again")
            }
            return true
        case .keyDown, .keyUp:
            switch fate(of: event, isRelease: type == .keyUp) {
            case .pass:
                // The tap may have stayed only for this one.
                if type == .keyUp { onMain { self.removeIfDone() } }
                return true
            case .hold:
                onMain { self.answerNext() }
                return false
            case .drop:
                return false
            }
        case .flagsChanged:
            let flags = event.flags
            onMain { self.handlers?.modifiers?(flags) }
            return true
        default:
            return true
        }
    }

    /// The run loop hands `work` over when the callback has returned.
    private nonisolated func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
        KeyTapThread.perform { DispatchQueue.main.async(execute: work) }
    }

    /// To the app, to the mode, or to nobody.
    private enum Fate { case pass, hold, drop }

    private nonisolated func fate(of event: CGEvent, isRelease: Bool) -> Fate {
        guard let copy = event.copy() else { return .pass }
        let key = Held(
            event: copy, isRelease: isRelease,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            code: event.keyCode, time: clock())
        return state.withLock { state in
            if let own = state.sent.firstIndex(of: Sent(code: key.code, isRelease: isRelease)) {
                state.sent.remove(at: own)
                return .pass
            }
            guard !state.givesUp(at: key.time) else { return .pass }
            // After the mode has ended, a key still waits behind the ones that
            // the app has not got yet.
            let isBusy = state.handlers != nil || !state.held.isEmpty || !state.sent.isEmpty
            if isRelease {
                // The app gets a release at once, but never before its press.
                guard let isPosted = state.pressed.removeValue(forKey: key.code),
                      isPosted || key.code == state.handlers?.release?.key
                        || state.held.contains(where: { $0.code == key.code })
                else { return .pass }
            } else if key.isRepeat {
                // The key that ended the mode can still be down.
                guard isBusy else { return state.pressed[key.code] == false ? .drop : .pass }
            } else {
                state.pressed[key.code] = isBusy ? false : nil
                guard isBusy else { return .pass }
            }
            state.held.append(key)
            return .hold
        }
    }

    /// Let the mode answer the oldest key. Runs once for each key held.
    private func answerNext() {
        guard !state.withLock({ $0.isHolding }) else { return }
        let now = clock()
        let next = state.withLock { $0.givesUp(at: now) ? nil : $0.held.first }
        if let next {
            let (reachesApp, act) = answer(next)
            if !reachesApp { state.withLock { _ = $0.held.removeFirst() } }
            act()
            if reachesApp {
                // `act` may take so long that the tap gives up.
                if !state.withLock({ $0.gaveUp }) { sendAgain(next) }
                state.withLock { _ = $0.held.removeFirst() }
            }
        }
        let gaveUp = state.withLock { state in
            if state.gaveUp { state.held = [] }
            return state.gaveUp
        }
        if gaveUp { handlers?.gaveUp() }
        removeIfDone()
    }

    /// Without handlers, a key before this one has ended the mode.
    private func answer(_ key: Held) -> (reachesApp: Bool, act: () -> Void) {
        if key.isRelease {
            let isForTheMode = key.code == handlers?.release?.key
            return (isForTheMode ? handlers?.release?.reachesApp() ?? true : true, {})
        }
        if key.isRepeat {
            // The repeats of a key go where its press went. Another mode took
            // the press of a held label, and none took that of the hotkey.
            guard let reachedApp = answers[key.code] else { return (false, {}) }
            guard let handlers, !reachedApp else { return (reachedApp, {}) }
            let answer = handlers.keyDown(KeyPress(key.event, time: key.time))
            return (false, answer.act)
        }
        let answer = handlers?.keyDown(KeyPress(key.event, time: key.time))
            ?? (reachesApp: true, act: {})
        answers[key.code] = answer.reachesApp
        return answer
    }

    private func sendAgain(_ key: Held) {
        state.withLock {
            $0.sent.append(Sent(code: key.code, isRelease: key.isRelease))
            if !key.isRelease, $0.pressed[key.code] != nil { $0.pressed[key.code] = true }
        }
        send(key.event)
    }

    func hold() {
        state.withLock { $0.isHolding = true }
    }

    func uninstall() {
        let next = Self.current === self ? nil : Self.current
        if next == nil { Self.current = nil }
        let kept = state.withLock { state -> [Held] in
            state.handlers = nil
            guard state.isHolding else { return [] }
            state.isHolding = false
            // Without a next mode they stay here, and the app gets them.
            defer { if next != nil { state.held = [] } }
            return state.held
        }
        next?.take(kept)
        for _ in kept { onMain { (next ?? self).answerNext() } }
        removeIfDone()
    }

    /// The tap of the mode that is up.
    static weak var current: KeyTap?

    /// Keys that were typed before this tap had the keyboard.
    func take(_ kept: [Held]) {
        state.withLock { state in
            state.held.insert(contentsOf: kept, at: 0)
            for key in kept where !key.isRepeat {
                state.pressed[key.code] = key.isRelease ? nil : false
            }
        }
    }

    /// Without handlers and held keys the tap only lets events pass. It goes
    /// away in two steps, because an event that is on its way through a tap is
    /// lost when its port closes (macOS 26.5: 10 of 40 keys were lost or came
    /// late, 2026-12-23), and the key that ended the mode is often on its way.
    private func removeIfDone() {
        guard isDone else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger) {
            guard self.isDone, let port = self.state.withLock({ $0.port }) else { return }
            self.state.withLock { $0.port = nil }
            CGEvent.tapEnable(tap: port, enable: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger) { self.close(port) }
        }
    }

    /// While a key is down whose press the tap has taken, its repeats and its
    /// release have to come through here.
    var isDone: Bool {
        state.withLock {
            $0.handlers == nil && $0.held.isEmpty && ($0.gaveUp || $0.pressed.isEmpty)
        }
    }

    private func close(_ port: CFMachPort) {
        nonisolated(unsafe) let port = port
        // On the thread of the callback, so that none is running.
        KeyTapThread.perform {
            CFMachPortInvalidate(port)
            Unmanaged.passUnretained(self).release()
        }
    }

    private static let linger: TimeInterval = 0.5
}

/// The thread whose run loop calls the tap. It lives as long as perch, and
/// sleeps while no mode is up.
enum KeyTapThread {
    nonisolated(unsafe) static let runLoop: CFRunLoop = {
        nonisolated(unsafe) var runLoop: CFRunLoop?
        let started = DispatchSemaphore(value: 0)
        let thread = Thread {
            runLoop = CFRunLoopGetCurrent()
            // A run loop with nothing to wait for returns at once.
            RunLoop.current.add(NSMachPort(), forMode: .common)
            started.signal()
            CFRunLoopRun()
        }
        thread.name = "perch.keytap"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
        return runLoop!
    }()

    /// Runs `work` in the next turn of the run loop.
    static func perform(_ work: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(runLoop)
    }
}

extension CGEvent {
    fileprivate var keyCode: CGKeyCode {
        CGKeyCode(getIntegerValueField(.keyboardEventKeycode))
    }
}

extension KeyPress {
    /// Reads a keyDown event. Main thread only: it asks AppKit for the
    /// current keyboard layout.
    init(_ event: CGEvent, time: TimeInterval = 0) {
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
            code: event.keyCode,
            flags: event.flags,
            typed: typed,
            bare: bare?.lowercased() ?? typed,
            time: time,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
    }
}
