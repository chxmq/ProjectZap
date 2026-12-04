import Cocoa
import ApplicationServices

/// Global hotkeys via a CGEventTap (session level). Unlike
/// `NSEvent.addGlobalMonitorForEvents`, this:
///   1. fires regardless of which app is focused — including Zap itself, and
///   2. CONSUMES the matched event, so neither the OS nor other apps also react
///      to the combo (no more clashing with input-source switching etc).
///
/// Requires Accessibility permission (Zap already needs it). Built-in combos use
/// Control+Option+Command, which the OS and apps essentially never reserve; the
/// Settings hotkeys (HotkeyManager) use whatever the user bound.
///
/// The tap is installed on the MAIN run loop, so its callback runs on the main
/// thread. Registered actions hop to the main actor via `Task { @MainActor }`.
final class KeyEventTap: @unchecked Sendable {
    static let shared = KeyEventTap()

    struct Hotkey {
        let keyCode: CGKeyCode
        let flags: CGEventFlags     // required modifier set
        let name: String
        let action: () -> Void
    }

    /// An observe-only matcher: fires when a key combo is pressed but does NOT
    /// consume the event, so the combo still reaches the OS / focused app (e.g.
    /// ⌘Space still opens Spotlight while also advancing a guide step).
    struct KeyObserver {
        let id: UUID
        let keyCode: CGKeyCode
        let flags: CGEventFlags     // required modifier set ([] = no modifiers)
        let action: () -> Void
    }

    /// Observe-only click matcher. Unlike NSEvent global monitors — which miss
    /// clicks consumed by menu/Dock tracking loops — the event tap sees every
    /// click, so click-to-advance works on menu items and Dock icons too.
    /// `axPoint` is the click location in AX/Quartz global coords (top-left).
    struct ClickObserver {
        let id: UUID
        let action: (_ axPoint: CGPoint, _ isRight: Bool) -> Void
    }

    /// A push-to-talk hotkey: `onPress` fires on keyDown, `onRelease` on the
    /// keyUp of the SAME key — so the user holds it to talk and releases to
    /// finalize. Consumes both events.
    struct HoldHotkey {
        let keyCode: CGKeyCode
        let flags: CGEventFlags
        let name: String
        let onPress: () -> Void
        let onRelease: () -> Void
    }

    private(set) var hotkeys: [Hotkey] = []
    private var holdHotkeys: [HoldHotkey] = []
    /// The key currently held down as a push-to-talk hotkey (nil = none).
    private var activeHoldKey: CGKeyCode?
    /// Right ⌘ held alone = push-to-talk. Modifier keys arrive as flagsChanged,
    /// not keyDown/keyUp, so they need their own path. Never consumed —
    /// consuming modifier events wedges keyboard state.
    private var commandHold: (onStart: () -> Void, onSubmit: () -> Void, onCancel: () -> Void)?
    private var commandHoldState = CommandHold()
    /// Bare-Esc handler. Returns true when it actually stopped something (then
    /// the Esc is consumed); false = nothing running, Esc passes through, so
    /// we never steal Esc from other apps.
    var escStopAction: (() -> Bool)?
    private var observers: [KeyObserver] = []
    private var clickObservers: [ClickObserver] = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Modifiers we treat as significant when matching (ignore caps-lock, fn…).
    static let significantMask: UInt64 =
        CGEventFlags.maskControl.rawValue
        | CGEventFlags.maskAlternate.rawValue
        | CGEventFlags.maskCommand.rawValue
        | CGEventFlags.maskShift.rawValue

    /// Control+Option+Command — the safe "almost never reserved" modifier set.
    static let cmdOptCtrl: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]

    private init() {}

    func register(keyCode: CGKeyCode, flags: CGEventFlags = KeyEventTap.cmdOptCtrl, name: String, action: @escaping () -> Void) {
        hotkeys.append(Hotkey(keyCode: keyCode, flags: flags, name: name, action: action))
    }

    func unregister(name: String) {
        hotkeys.removeAll { $0.name == name }
    }

    /// Registers a hold-to-talk hotkey (fires onPress on keyDown, onRelease on
    /// keyUp of the same key).
    func registerHold(keyCode: CGKeyCode, flags: CGEventFlags = KeyEventTap.cmdOptCtrl, name: String,
                      onPress: @escaping () -> Void, onRelease: @escaping () -> Void) {
        holdHotkeys.append(HoldHotkey(keyCode: keyCode, flags: flags, name: name, onPress: onPress, onRelease: onRelease))
    }

    /// Right Command key (keycode 54). Holding it ALONE does nothing system-
    /// wide, which makes it the perfect one-finger push-to-talk for people who
    /// can't remember (or press) three-modifier combos.
    static let rightCommandKeyCode: CGKeyCode = 54

    /// Registers right-⌘ push-to-talk (rules in `CommandHold`). Observe-only.
    func registerRightCommandHold(onStart: @escaping () -> Void, onSubmit: @escaping () -> Void,
                                  onCancel: @escaping () -> Void) {
        commandHold = (onStart, onSubmit, onCancel)
    }

    /// Adds a transient observe-only matcher (does NOT consume the event). Returns
    /// an id to remove it with `removeKeyObserver`. Used by the guidance engine to
    /// advance a "press this key combo" step the instant the user presses it —
    /// including system combos like ⌘Space that an NSEvent global monitor never
    /// sees (the OS consumes them for Spotlight before the monitor fires).
    @discardableResult
    func addKeyObserver(keyCode: CGKeyCode, flags: CGEventFlags, action: @escaping () -> Void) -> UUID {
        let id = UUID()
        observers.append(KeyObserver(id: id, keyCode: keyCode, flags: flags, action: action))
        return id
    }

    func removeKeyObserver(_ id: UUID?) {
        guard let id = id else { return }
        observers.removeAll { $0.id == id }
    }

    /// Adds an observe-only click matcher (never consumes). Returns an id for
    /// `removeClickObserver`. The action runs on the main run loop thread.
    @discardableResult
    func addClickObserver(action: @escaping (_ axPoint: CGPoint, _ isRight: Bool) -> Void) -> UUID {
        let id = UUID()
        clickObservers.append(ClickObserver(id: id, action: action))
        return id
    }

    func removeClickObserver(_ id: UUID?) {
        guard let id = id else { return }
        clickObservers.removeAll { $0.id == id }
    }

    /// Creates and enables the event tap. If Accessibility isn't granted yet the
    /// tap can't be created — retry every few seconds so hotkeys come alive the
    /// moment the user grants permission (previously they stayed dead until the
    /// app was relaunched).
    func start() {
        guard eventTap == nil else { return }

        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)   // modifier holds (right ⌘ PTT)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
            let manager = Unmanaged<KeyEventTap>.fromOpaque(refcon).takeUnretainedValue()
            return manager.handle(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,            // .defaultTap can consume events
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            DebugLogger.log("HOTKEY", "could not create event tap (Accessibility not granted?) — retrying in 3s")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.start()
            }
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        DebugLogger.log("HOTKEY", "event tap active — \(hotkeys.count) hotkeys (⌃⌥⌘ combos)")
    }

    // MARK: - Event handling (runs on the main run loop thread)

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // The system disables the tap on timeout / heavy input — re-enable it.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        // Clicks: observe-only, NEVER consumed. event.location is already in
        // Quartz global coordinates (top-left origin) — i.e. AX coords.
        if type == .leftMouseDown || type == .rightMouseDown {
            let point = event.location
            let isRight = type == .rightMouseDown
                || (type == .leftMouseDown && event.flags.contains(.maskControl))
            for obs in clickObservers { obs.action(point, isRight) }
            applyCommandHold(commandHoldState.otherInput())   // ⌘-click
            return Unmanaged.passUnretained(event)
        }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))

        // Right ⌘ push-to-talk: modifiers fire flagsChanged; the keycode says
        // WHICH key changed. Observe-only — modifier events are never consumed.
        if type == .flagsChanged {
            if keyCode == Self.rightCommandKeyCode {
                // Device bits say which ⌘ is down (left 0x08, right 0x10): the plain ⌘ flag
                // stays set while left ⌘ is held, which used to leave the hold stuck "down".
                let raw = event.flags.rawValue
                let down = raw & 0x10 != 0 || (event.flags.contains(.maskCommand) && raw & 0x08 == 0)
                if down {
                    let others = raw & (CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue
                                        | CGEventFlags.maskShift.rawValue | 0x08)
                    applyCommandHold(commandHoldState.press(at: ProcessInfo.processInfo.systemUptime, alone: others == 0))
                    // +20 ms so float rounding never lands the tick just short of the threshold.
                    DispatchQueue.main.asyncAfter(deadline: .now() + CommandHold.threshold + 0.02) { [weak self] in
                        guard let self else { return }
                        self.applyCommandHold(self.commandHoldState.tick(at: ProcessInfo.processInfo.systemUptime))
                    }
                } else {
                    applyCommandHold(commandHoldState.release())
                }
            } else {
                applyCommandHold(commandHoldState.otherInput())   // ⇧, ⌥, ⌃ or left ⌘ joined: a shortcut
            }
            return Unmanaged.passUnretained(event)
        }

        // Any key while right ⌘ is down makes it a shortcut, not push-to-talk.
        if type == .keyDown { applyCommandHold(commandHoldState.otherInput()) }

        // keyUp: only interesting to end a push-to-talk hold. We match on the
        // KEY ALONE (not modifiers) because the user often lifts ⌘/⌥/⌃ before
        // the letter, so by keyUp the modifier flags may already be gone.
        if type == .keyUp {
            if let held = activeHoldKey, held == keyCode {
                activeHoldKey = nil
                for h in holdHotkeys where h.keyCode == keyCode {
                    DebugLogger.log("HOTKEY", "hold '\(h.name)' released")
                    h.onRelease()
                }
                return nil // consume the matching keyUp
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        let mods = event.flags.rawValue & Self.significantMask
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        // Push-to-talk hotkeys: start on keyDown, hold consumes auto-repeats.
        for h in holdHotkeys where h.keyCode == keyCode && mods == h.flags.rawValue {
            if !isRepeat {
                activeHoldKey = keyCode
                DebugLogger.log("HOTKEY", "hold '\(h.name)' pressed")
                h.onPress()
            }
            return nil
        }

        let matching = observers.filter { $0.keyCode == keyCode && mods == ($0.flags.rawValue & Self.significantMask) }
        let hotkey = hotkeys.first { $0.keyCode == keyCode && mods == $0.flags.rawValue }
        let route = Self.route(keyCode: keyCode, mods: mods, isRepeat: isRepeat,
                               observerMatches: !matching.isEmpty, hotkeyMatches: hotkey != nil,
                               heldKey: activeHoldKey)

        // Bare Esc stops a running guide/agent. The handler reports whether it
        // stopped anything; when nothing was running the Esc passes through.
        if route.tryEscStop, let stop = escStopAction, stop() {
            DebugLogger.log("HOTKEY", "Esc → stopped running guide/agent")
            return nil // consume
        }
        if route.runObservers { matching.forEach { $0.action() } }
        if route.runHotkey, let hotkey {
            DebugLogger.log("HOTKEY", "matched '\(hotkey.name)' — consuming event")
            hotkey.action()
        }
        return route.consume ? nil : Unmanaged.passUnretained(event)
    }

    /// What a keyDown (past the hold hotkeys) does. Pure so it can be tested.
    struct KeyRoute: Equatable {
        var runObservers = false
        var tryEscStop = false   // consumed only if the stop handler stopped something
        var runHotkey = false
        var consume = false
    }

    /// The current step's own key observer wins: a "press Escape" step's Esc must
    /// not stop the guide, and describe mode's ⌃⌥⌘N means "found it", not a paid
    /// re-detect. Observers and hotkeys fire on the initial press only; a hotkey
    /// combo is consumed (incl. auto-repeats) so it never leaks to the app, while
    /// observe-only combos still reach the OS / focused app. With an observer, only
    /// a ⌃⌥⌘ hotkey is consumed: a "press ⇧⌘G" step must still reach Finder even
    /// if the user bound ⇧⌘G to a Zap hotkey.
    static func route(keyCode: CGKeyCode, mods: UInt64, isRepeat: Bool,
                      observerMatches: Bool, hotkeyMatches: Bool, heldKey: CGKeyCode? = nil) -> KeyRoute {
        // A held push-to-talk key's auto-repeats outlive its modifiers (users lift ⌃⌥⌘
        // before V); swallow them or "vvvv" lands in the focused app.
        if isRepeat && keyCode == heldKey { return KeyRoute(consume: true) }
        if observerMatches {
            return KeyRoute(runObservers: !isRepeat, consume: hotkeyMatches && mods == cmdOptCtrl.rawValue)
        }
        return KeyRoute(tryEscStop: keyCode == 53 && mods == 0,
                        runHotkey: hotkeyMatches && !isRepeat, consume: hotkeyMatches)
    }

    private func applyCommandHold(_ decision: CommandHold.Decision) {
        guard decision != .none, let hold = commandHold else { return }
        DebugLogger.log("HOTKEY", "right ⌘ hold → \(decision)")
        switch decision {
        case .start: hold.onStart()
        case .submit: hold.onSubmit()
        case .cancel: hold.onCancel()
        case .none: break
        }
    }
}

/// Right-⌘ push-to-talk, decided from key events alone so it can be tested.
/// Talking starts only once right ⌘ has been held by itself past `threshold`.
/// Any other key, click or modifier during the hold means a shortcut (⌘C, ⌘Tab,
/// ⌘-click…): it never starts talking, and if talking already began it is
/// cancelled without a word. Releasing after a real hold submits the speech.
struct CommandHold {
    enum Decision: Equatable { case none, start, cancel, submit }
    static let threshold: TimeInterval = 0.35

    private enum Phase: Equatable { case idle, held(since: TimeInterval), shortcut, talking }
    private var phase = Phase.idle

    /// Right ⌘ went down; `alone` is false when another modifier is already held.
    mutating func press(at time: TimeInterval, alone: Bool) -> Decision {
        let wasTalking = phase == .talking   // a second press means the tap missed the release
        phase = alone ? .held(since: time) : .shortcut
        return wasTalking ? .cancel : .none
    }

    /// Timer after a press: starts talking once right ⌘ has been held alone long enough.
    mutating func tick(at time: TimeInterval) -> Decision {
        guard case .held(let since) = phase, time - since >= Self.threshold else { return .none }
        phase = .talking
        return .start
    }

    /// Another key, click or modifier.
    mutating func otherInput() -> Decision {
        switch phase {
        case .idle, .shortcut: return .none
        case .held: phase = .shortcut; return .none
        case .talking: phase = .shortcut; return .cancel
        }
    }

    mutating func release() -> Decision {
        defer { phase = .idle }
        return phase == .talking ? .submit : .none
    }
}
