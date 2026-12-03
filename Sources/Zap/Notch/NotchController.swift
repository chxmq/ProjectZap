import AppKit
import Combine
import DynamicNotchKit
import SwiftUI

/// Zap's notch, drawn by DynamicNotchKit: hidden when idle, compact (the bolt and the step count)
/// while a guide runs, expanded for the panel. Its panel is non-activating, so Zap never takes
/// activation from the learner's app; it takes the keyboard only when summoned or clicked.
@MainActor
final class NotchController {
    static let shared = NotchController()

    static let hoverDelay: TimeInterval = 0.3

    private let notch: DynamicNotch<NotchView, GuideBolt, GuideStepCount>
    private(set) var isExpanded = false
    /// Opened by resting the pointer on the notch: closes again when the pointer leaves.
    private var openedByHover = false
    private var hoverTimer: DispatchWorkItem?
    private var monitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()

    /// DNK's panel, while it is on screen.
    var panel: NSWindow? { notch.windowController?.window }

    private init() {
        // No .keepVisible: it would hold off hide() while the pointer is over the panel (Esc, the close button).
        notch = DynamicNotch(hoverBehavior: [], style: .auto) {
            NotchView()
        } compactLeading: {
            GuideBolt()
        } compactTrailing: {
            GuideStepCount()
        }
        watchPointer()
        // `isRunning` publishes before it changes, and `state` is already .complete for a finished guide.
        GuidanceEngine.shared.$isRunning.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.settle() } }
            .store(in: &cancellables)
    }

    // MARK: Entry points

    /// A hotkey, the menu bar or the Dock: open on the display the learner is looking at, ready to type.
    func summon() {
        openedByHover = false
        show(.expanded, key: true)
    }

    func toggle() { isExpanded ? dismiss() : summon() }

    func dismiss() {
        guard isExpanded else { return }
        // The Done card has been seen; next time the panel opens on the field.
        if GuidanceEngine.shared.state == .complete { GuidanceEngine.shared.state = .idle }
        settle()
    }

    /// Where the notch rests when no one is using the panel: the Done card, the guide's progress, or nothing.
    static func resting(guideRunning: Bool, guideComplete: Bool) -> DynamicNotchState {
        if guideComplete { return .expanded }
        return guideRunning ? .compact : .hidden
    }

    private func settle() {
        let engine = GuidanceEngine.shared
        openedByHover = false
        show(Self.resting(guideRunning: engine.isRunning, guideComplete: engine.state == .complete))
    }

    private func show(_ state: DynamicNotchState, key: Bool = false) {
        hoverTimer?.cancel()
        isExpanded = state == .expanded
        if !isExpanded { releaseKeyboard() }
        // Compact lives on the notched display (DNK hides compact on displays without one).
        guard let screen = state == .compact ? Self.notchedScreen : Self.pointerScreen else { return }
        // DNK's .auto picks its notch style exactly when both auxiliary areas exist.
        if isExpanded { NotchModel.shared.notchHeight = screen.auxiliaryTopLeftArea != nil ? screen.safeAreaInsets.top : 0 }
        Task {
            switch state {
            case .expanded: await notch.expand(on: screen)
            case .compact: await notch.compact(on: screen)
            case .hidden: await notch.hide()
            }
        }
        // DNK creates and orders in its panel synchronously, before its first await; this runs after that.
        DispatchQueue.main.async { [weak self] in
            guard let panel = self?.panel else { return }
            panel.collectionBehavior.insert(.fullScreenAuxiliary)
            // DNK's panel overrides canBecomeKey to true and is .nonactivatingPanel: key without activating Zap.
            if key { panel.makeKey() }
        }
    }

    /// A key panel keeps the keyboard while it stays on screen (compact); step it out and back
    /// so typing returns to the learner's app.
    private func releaseKeyboard() {
        guard let panel, panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    // MARK: Pointer

    private func watchPointer() {
        // Over the panel, DNK tracks hover itself.
        notch.$isHovering.removeDuplicates()
            .sink { [weak self] in self?.hoverChanged(inside: $0) }
            .store(in: &cancellables)
        // With the panel hidden nothing of Zap's is on the notch, so watch the pointer there directly.
        // Moves over other apps (outside the visible shape) also close a hover-opened panel.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.hoverChanged(inside: Self.pointerOnNotch) }
        }) { monitors.append(m) }
        // Clicks in other apps: outside the open panel they close it; on the bare notch they open it.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isExpanded { self.dismiss() } else if Self.pointerOnNotch { self.summon() }
            }
        }) { monitors.append(m) }
        // Clicks on the panel (which make it key): keep a hover-opened panel, open the compact one.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel else { return }
                if self.isExpanded { self.openedByHover = false } else { self.summon() }
            }
            return event
        }) { monitors.append(m) }
    }

    private func hoverChanged(inside: Bool) {
        hoverTimer?.cancel()
        if inside, !isExpanded {
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.isExpanded else { return }
                    self.show(.expanded)
                    self.openedByHover = true
                }
            }
            hoverTimer = item
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverDelay, execute: item)
        } else if !inside, isExpanded, openedByHover {
            settle()
        }
    }

    // MARK: Screens

    private static var notchedScreen: NSScreen? {
        NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil } ?? NSScreen.screens.first
    }

    private static var pointerScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? notchedScreen
    }

    /// Whether the pointer is on a hardware notch (the gap between the menu bar's two halves).
    private static var pointerOnNotch: Bool {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.contains { s in
            guard let left = s.auxiliaryTopLeftArea?.width, let right = s.auxiliaryTopRightArea?.width else { return false }
            let notch = CGRect(x: s.frame.minX + left, y: s.frame.maxY - s.safeAreaInsets.top,
                               width: s.frame.width - left - right, height: s.safeAreaInsets.top)
            // The pointer stops on the top row of pixels, which CGRect.contains leaves out.
            return notch.insetBy(dx: 0, dy: -1).contains(p)
        }
    }
}
