import AppKit
import Combine
import Foundation

/// The configurable Settings hotkeys, registered as consuming `KeyEventTap`
/// hotkeys: the focused app does not also act on the combo, so the defaults use
/// ⌃⌥⌘, which apps essentially never reserve. The session tap also sees keys typed
/// in Zap's own windows. Whenever the user changes a binding the hotkeys are
/// re-registered, so changes take effect immediately.
final class HotkeyManager {
    static let shared = HotkeyManager()

    private var actionHandlers: [HotkeyAction: () -> Void] = [:]
    private var observers: Set<AnyCancellable> = []
    /// Set while Settings records a new combo: the tap would otherwise swallow an
    /// already-bound combo and run its action instead of letting it be recorded.
    var paused = false { didSet { installHotkeys() } }

    private init() {}

    func register(actions: [HotkeyAction: () -> Void]) {
        self.actionHandlers = actions
        installHotkeys()

        observers.removeAll()
        AppSettings.shared.$hotkeyBindings
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.installHotkeys() }
            .store(in: &observers)
    }

    /// Replaces each action's tap hotkey with its current binding. The tap needs an
    /// EXACT modifier match, so binding `⌘⇧;` does not also fire (and swallow) `⌘⇧⌥;`.
    private func installHotkeys() {
        let tap = KeyEventTap.shared
        for action in HotkeyAction.allCases {
            tap.unregister(name: action.rawValue)
            guard !paused, let handler = actionHandlers[action] else { continue }
            let binding = AppSettings.shared.binding(for: action)
            tap.register(keyCode: CGKeyCode(binding.keyCode), flags: Self.tapFlags(binding), name: action.rawValue) {
                Task { @MainActor in handler() }
            }
        }
    }

    /// NSEvent.ModifierFlags and CGEventFlags use the same ⇧⌃⌥⌘ bits (the NX_*MASK
    /// values), so the raw value carries over once caps lock, fn etc. are masked off.
    static func tapFlags(_ binding: HotkeyBinding) -> CGEventFlags {
        CGEventFlags(rawValue: UInt64(binding.flags) & KeyEventTap.significantMask)
    }
}
