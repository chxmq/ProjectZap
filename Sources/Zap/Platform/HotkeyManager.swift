import AppKit
import Combine
import Foundation

/// Global hotkey monitor backed by `NSEvent.addGlobalMonitorForEvents`.
///
/// Each `HotkeyAction` is bound to its own configurable combo. Whenever the
/// user changes any binding via Settings, the manager rebuilds its monitor,
/// so changes take effect immediately.
final class HotkeyManager {
    static let shared = HotkeyManager()

    private var globalMonitor: Any?
    /// Local monitor — fires when **Zap itself** is the frontmost app.
    /// `addGlobalMonitorForEvents` only delivers events from *other* apps,
    /// so without a local twin, hotkeys silently no-op while the user is
    /// interacting with Zap's own windows (notch panel, Settings window).
    private var localMonitor: Any?
    private var actionHandlers: [HotkeyAction: () -> Void] = [:]
    private var observers: Set<AnyCancellable> = []

    private init() {}

    func register(actions: [HotkeyAction: () -> Void]) {
        self.actionHandlers = actions
        installMonitor()

        observers.removeAll()
        AppSettings.shared.$hotkeyBindings
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.installMonitor() }
            .store(in: &observers)
    }

    private func installMonitor() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }

        // Snapshot current bindings so the closure does not read mutable state.
        let snapshot: [(HotkeyAction, HotkeyBinding)] = HotkeyAction.allCases.map {
            ($0, AppSettings.shared.binding(for: $0))
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event: event, snapshot: snapshot, swallow: false)
        }

        // Local monitor returns the event back to the responder chain unless
        // the binding matched and we want to swallow it, so e.g. Cmd+; in a
        // text field still types ";" if the user hasn't bound that combo.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event: event, snapshot: snapshot, swallow: true) ? nil : event
        }
    }

    /// Returns `true` if the event matched a registered hotkey (callers
    /// can use this to swallow the event). Always invokes the matching
    /// handler on the main actor.
    ///
    /// We require an EXACT modifier match (not "configured ⊆ pressed") so
    /// binding `⌘⇧;` does not also fire on `⌘⇧⌥;` — which would steal
    /// other apps' shortcuts and let a tighter binding (`⌘C`) eat a
    /// looser one's events (`⌘⇧C`).
    @discardableResult
    private func handle(event: NSEvent, snapshot: [(HotkeyAction, HotkeyBinding)], swallow: Bool) -> Bool {
        let activeMods = event.modifierFlags.intersection(Self.trackedModifiers)
        for (action, binding) in snapshot where event.keyCode == binding.keyCode {
            let configured = NSEvent.ModifierFlags(rawValue: binding.flags)
                .intersection(Self.trackedModifiers)
            guard activeMods == configured else { continue }
            if let handler = self.actionHandlers[action] {
                Task { @MainActor in handler() }
                return swallow
            }
        }
        return false
    }

    /// We compare against this fixed set so device-state flags (caps lock,
    /// numeric pad, function key, system mask bits) on the event don't
    /// flip an otherwise valid match into a miss.
    private static let trackedModifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]
}
