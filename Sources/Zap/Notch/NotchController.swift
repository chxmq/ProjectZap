import AppKit
import Combine
import SwiftUI

/// What the notch view draws. The controller writes it; the view reports back its content height.
@MainActor
final class NotchStage: ObservableObject {
    @Published var phase: NotchPhase = .closed
    @Published var layout: NotchLayout
    /// Height of the open panel's content, measured by the view.
    @Published var contentHeight: CGFloat = 0
    /// Sends clicks on the shape, Esc and the close button to the controller.
    var send: (NotchEvent) -> Void = { _ in }

    init(layout: NotchLayout) { self.layout = layout }
}

extension NotchLayout {
    init(screen: NSScreen) {
        self.init(screenFrame: screen.frame,
                  auxLeftWidth: screen.auxiliaryTopLeftArea?.width,
                  auxRightWidth: screen.auxiliaryTopRightArea?.width,
                  safeAreaTop: screen.safeAreaInsets.top,
                  menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY)
    }

    /// The built-in display when it has a notch, else the one with the menu bar.
    static var homeScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }
}

/// Owns Zap's one window: a transparent canvas fixed at the top of the screen that never
/// resizes. Only the shape inside animates. The canvas takes the pointer only over the shape,
/// takes the keyboard only when asked, and never activates Zap, so the learner's app keeps focus.
@MainActor
final class NotchController {
    static let shared = NotchController()

    let stage: NotchStage
    private let panel: NotchCanvas
    private var state = NotchState()
    private var openTimer: DispatchWorkItem?
    private var closeTimer: DispatchWorkItem?
    private var monitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()

    private init() {
        let screen = NotchLayout.homeScreen
        let layout = screen.map(NotchLayout.init(screen:))
            ?? NotchLayout(screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900), auxLeftWidth: nil,
                           auxRightWidth: nil, safeAreaTop: 0, menuBarHeight: 24)
        stage = NotchStage(layout: layout)
        panel = NotchCanvas(contentRect: layout.canvas)
        let host = NotchHostingView(rootView: NotchView(stage: stage))
        host.frame = NSRect(origin: .zero, size: NotchLayout.canvasSize)
        panel.contentView = host
        panel.setFrame(layout.canvas, display: false)
        panel.orderFrontRegardless()

        stage.send = { [weak self] in self?.send($0) }
        watchPointer()
        watchApp()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout(on: NotchLayout.homeScreen) }
        }
    }

    // MARK: Entry points

    /// A hotkey, the menu bar or the Dock: open on the display the learner is looking at, ready to type.
    func summon() {
        followPointerScreen()
        send(.summoned)
    }

    func toggle() {
        if state.phase != .open { followPointerScreen() }
        send(.toggled)
    }

    func dismiss() { send(.escape) }

    // MARK: Events

    func send(_ event: NotchEvent) {
        let wasOpen = state.phase == .open
        let effects = NotchStateMachine.reduce(&state, event, now: Date())
        effects.forEach(perform)
        if stage.phase != state.phase { stage.phase = state.phase }
        if wasOpen, state.phase != .open { didClose() }
        updatePointerCapture()
    }

    private func perform(_ effect: NotchEffect) {
        switch effect {
        case .scheduleOpen(let delay):
            openTimer?.cancel()
            openTimer = schedule(after: delay) { [weak self] in self?.send(.hoverElapsed) }
        case .scheduleClose(let delay):
            closeTimer?.cancel()
            closeTimer = schedule(after: delay) { [weak self] in self?.send(.closeElapsed) }
        case .cancelTimers:
            openTimer?.cancel()
            closeTimer?.cancel()
        case .takeKeyboard:
            panel.allowsKey = true
            panel.makeKeyAndOrderFront(nil)
        case .releaseKeyboard:
            panel.allowsKey = false
            releaseKeyFocus()
        case .haptic:
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func schedule(after delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    /// A key panel keeps the keyboard until it leaves the screen. Once the shape has finished
    /// closing, step the canvas out and back so typing returns to the learner's app.
    private func releaseKeyFocus() {
        guard panel.isKeyWindow else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.panel.allowsKey, self.panel.isKeyWindow else { return }
            self.panel.orderOut(nil)
            self.panel.orderFrontRegardless()
        }
    }

    private func didClose() {
        // The Done card has been seen; next time the panel opens on the field.
        if GuidanceEngine.shared.state == .complete { GuidanceEngine.shared.state = .idle }
        // Opened on another display: go back to the notch once the shape has shrunk.
        guard let home = NotchLayout.homeScreen, stage.layout.screen != home.frame else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.state.phase == .closed else { return }
            self.relayout(on: home)
        }
    }

    // MARK: Screens

    private func followPointerScreen() {
        guard state.phase != .open, !state.guideRunning else { return }
        let mouse = NSEvent.mouseLocation
        relayout(on: NSScreen.screens.first { $0.frame.contains(mouse) })
    }

    private func relayout(on screen: NSScreen?) {
        guard let screen else { return }
        let layout = NotchLayout(screen: screen)
        guard layout != stage.layout else { return }
        stage.layout = layout
        panel.setFrame(layout.canvas, display: true)
        updatePointerCapture()
    }

    // MARK: Pointer

    private var interactiveRect: CGRect {
        stage.layout.interactiveRect(for: state.phase, contentHeight: stage.contentHeight)
    }

    private func watchPointer() {
        let moved: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }) { monitors.append(m) }
        // Clicks in other apps: outside the open panel they close it.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.interactiveRect.contains(NSEvent.mouseLocation) else { return }
                self.send(.outsideClick)
            }
        }) { monitors.append(m) }
        // Clicks on the shape: open it, or keep a hover-opened panel and give it the keyboard.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel else { return }
                self.send(.clicked)
            }
            return event
        }) { monitors.append(m) }
    }

    private func pointerMoved() {
        let inside = interactiveRect.contains(NSEvent.mouseLocation)
        if inside != state.pointerInside { send(inside ? .pointerEntered : .pointerExited) }
        updatePointerCapture()
    }

    /// Over the shape the canvas takes the pointer; everywhere else clicks fall through.
    private func updatePointerCapture() {
        let ignore = !interactiveRect.contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    // MARK: App state

    private func watchApp() {
        let engine = GuidanceEngine.shared
        engine.$isRunning.removeDuplicates().dropFirst()
            .sink { [weak self] running in
                // `state` is set to .complete before `isRunning` drops, so a finished guide reads true here.
                let completed = engine.state == .complete
                DispatchQueue.main.async { self?.send(running ? .guideStarted : .guideEnded(completed: completed)) }
            }
            .store(in: &cancellables)

        // Text in the field, a question being answered, a plan being made, or the mic on.
        let notch = NotchModel.shared
        Publishers.CombineLatest4(notch.$text.map { !$0.isEmpty }, notch.$planning, notch.$listening, notch.session.$busy)
            .map { $0 || $1 || $2 || $3 }
            .removeDuplicates()
            .sink { [weak self] keep in DispatchQueue.main.async { self?.send(.keepOpenChanged(keep)) } }
            .store(in: &cancellables)

        stage.$contentHeight.removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updatePointerCapture() } }
            .store(in: &cancellables)
    }
}

/// The fixed, transparent window. It may become key only while the panel wants typing.
final class NotchCanvas: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        appearance = NSAppearance(named: .darkAqua)
    }
}

/// The first click on an inactive panel lands on the control under it instead of only focusing.
private final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
