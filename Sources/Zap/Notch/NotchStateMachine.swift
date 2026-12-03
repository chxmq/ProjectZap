import Foundation

struct NotchState: Equatable {
    var phase: NotchPhase = .closed
    /// Opened by resting the pointer on the notch: closes again when the pointer leaves.
    var openedByHover = false
    var openedAt: Date?
    var pointerInside = false
    var guideRunning = false
    /// Something the learner is in the middle of (text in the field, a question being answered).
    var keepOpen = false

    /// Where Zap returns to when the panel closes.
    var restingPhase: NotchPhase { guideRunning ? .live : .closed }
}

enum NotchEvent: Equatable {
    case pointerEntered, pointerExited
    case hoverElapsed, closeElapsed
    /// A click on the shape itself.
    case clicked
    /// A hotkey, the menu bar or the Dock: open and take the keyboard.
    case summoned
    case toggled
    case outsideClick
    case escape
    case guideStarted
    /// The guide ended; `completed` is false when the learner stopped it.
    case guideEnded(completed: Bool)
    case keepOpenChanged(Bool)
}

enum NotchEffect: Equatable {
    case scheduleOpen(after: TimeInterval)
    case scheduleClose(after: TimeInterval)
    case cancelTimers
    case takeKeyboard
    case releaseKeyboard
    case haptic
}

/// Every rule of the notch as a pure function, so each one is tested. Timers and focus changes
/// come back as effects for `NotchController` to carry out.
enum NotchStateMachine {
    static let hoverOpenDelay: TimeInterval = 0.3
    static let hoverCloseDelay: TimeInterval = 0.1
    /// The click that opened the panel can arrive as an "outside" click; ignore that long.
    static let outsideClickGrace: TimeInterval = 0.15

    static func reduce(_ state: inout NotchState, _ event: NotchEvent, now: Date) -> [NotchEffect] {
        switch event {
        case .pointerEntered:
            state.pointerInside = true
            switch state.phase {
            case .closed:
                state.phase = .peek
                return [.haptic, .scheduleOpen(after: hoverOpenDelay)]
            case .live:
                return [.haptic]
            case .open:
                return [.cancelTimers]
            case .peek:
                return []
            }

        case .pointerExited:
            state.pointerInside = false
            switch state.phase {
            case .peek:
                state.phase = state.restingPhase
                return [.cancelTimers]
            case .open where state.openedByHover && !state.keepOpen:
                return [.scheduleClose(after: hoverCloseDelay)]
            default:
                return []
            }

        case .hoverElapsed:
            guard state.phase == .peek, state.pointerInside else { return [] }
            open(&state, byHover: true, now: now)
            return []

        case .closeElapsed:
            guard state.phase == .open, state.openedByHover, !state.pointerInside, !state.keepOpen else { return [] }
            state.phase = state.restingPhase
            return []

        case .clicked:
            if state.phase == .open {
                // Clicking into a hover-opened panel keeps it; any click inside gives it the keyboard.
                guard state.openedByHover else { return [.takeKeyboard] }
                state.openedByHover = false
                return [.cancelTimers, .takeKeyboard]
            }
            open(&state, byHover: false, now: now)
            return [.cancelTimers, .takeKeyboard]

        case .summoned:
            if state.phase != .open { open(&state, byHover: false, now: now) }
            state.openedByHover = false
            return [.cancelTimers, .takeKeyboard]

        case .toggled:
            if state.phase == .open { return close(&state) }
            open(&state, byHover: false, now: now)
            return [.cancelTimers, .takeKeyboard]

        case .outsideClick:
            guard state.phase == .open else { return [] }
            if let openedAt = state.openedAt, now.timeIntervalSince(openedAt) < outsideClickGrace { return [] }
            return close(&state)

        case .escape:
            guard state.phase == .open else { return [] }
            return close(&state)

        case .guideStarted:
            state.guideRunning = true
            // The guide works on the learner's app; its progress lives in the wings.
            if state.phase == .open { return close(&state) }
            state.phase = .live
            return [.cancelTimers]

        case .guideEnded(let completed):
            state.guideRunning = false
            if completed {
                // The Done card needs to be seen, but not typed into.
                open(&state, byHover: false, now: now)
                return [.cancelTimers]
            }
            if state.phase != .open { state.phase = .closed }
            return [.cancelTimers]

        case .keepOpenChanged(let keep):
            state.keepOpen = keep
            if !keep, state.phase == .open, state.openedByHover, !state.pointerInside {
                return [.scheduleClose(after: hoverCloseDelay)]
            }
            return []
        }
    }

    private static func open(_ state: inout NotchState, byHover: Bool, now: Date) {
        state.phase = .open
        state.openedByHover = byHover
        state.openedAt = now
    }

    private static func close(_ state: inout NotchState) -> [NotchEffect] {
        state.phase = state.restingPhase
        state.openedByHover = false
        state.openedAt = nil
        return [.cancelTimers, .releaseKeyboard]
    }
}
