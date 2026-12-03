import ApplicationServices
import AppKit
import Foundation

/// Executes UI automation actions (click, type, keypress) via macOS
/// Accessibility and CGEvent APIs. Requires Accessibility permission.
enum AutomationExecutor {
    enum Action {
        case click(x: Double, y: Double)
        case doubleClick(x: Double, y: Double)
        case type(text: String)
        case keyPress(keyCode: UInt16, flags: CGEventFlags)
        case wait(seconds: Double)
    }

    struct ActionResult {
        let success: Bool
        let description: String
    }

    static func execute(actions: [Action]) async -> [ActionResult] {
        var results: [ActionResult] = []
        for action in actions {
            let result = await executeSingle(action)
            results.append(result)
            if !result.success { break }
        }
        return results
    }

    private static func executeSingle(_ action: Action) async -> ActionResult {
        guard PermissionChecker.isAccessibilityTrusted else {
            return ActionResult(success: false, description: "Accessibility permission required")
        }

        switch action {
        case let .click(x, y):
            return performClick(x: x, y: y, double: false)
        case let .doubleClick(x, y):
            return performClick(x: x, y: y, double: true)
        case let .type(text):
            return performType(text: text)
        case let .keyPress(keyCode, flags):
            return performKeyPress(keyCode: keyCode, flags: flags)
        case let .wait(seconds):
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return ActionResult(success: true, description: "Waited \(seconds)s")
        }
    }

    private static func performClick(x: Double, y: Double, double: Bool) -> ActionResult {
        let point = CGPoint(x: x, y: y)

        guard let mouseDown = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let mouseUp = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else {
            return ActionResult(success: false, description: "Failed to create mouse event")
        }

        if double {
            mouseDown.setIntegerValueField(.mouseEventClickState, value: 2)
            mouseUp.setIntegerValueField(.mouseEventClickState, value: 2)
        }

        mouseDown.post(tap: .cghidEventTap)
        mouseUp.post(tap: .cghidEventTap)

        if double {
            mouseDown.post(tap: .cghidEventTap)
            mouseUp.post(tap: .cghidEventTap)
        }

        let desc = double ? "Double-clicked" : "Clicked"
        return ActionResult(success: true, description: "\(desc) at (\(Int(x)), \(Int(y)))")
    }

    private static func performType(text: String) -> ActionResult {
        for char in text {
            let str = String(char) as CFString
            guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
            else { continue }

            var unichar = UniChar(char.utf16.first ?? 0)
            keyDown.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unichar)
            keyUp.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unichar)

            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.02)
        }
        return ActionResult(success: true, description: "Typed: \(text.prefix(50))")
    }

    private static func performKeyPress(keyCode: UInt16, flags: CGEventFlags) -> ActionResult {
        guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        else {
            return ActionResult(success: false, description: "Failed to create key event")
        }

        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        return ActionResult(success: true, description: "Key press: \(keyCode)")
    }

    // MARK: - LLM Action Parsing

    /// Parses a JSON action plan from the LLM into executable actions.
    /// Expected format: [{"action": "click", "x": 500, "y": 300}, {"action": "type", "text": "hello"}, ...]
    static func parseActions(from json: String, screenFrame: CGRect) -> [Action] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }

        var actions: [Action] = []
        for step in arr {
            guard let actionType = step["action"] as? String else { continue }
            switch actionType {
            case "click":
                if let x = step["x"] as? Double, let y = step["y"] as? Double {
                    actions.append(.click(x: x, y: y))
                    actions.append(.wait(seconds: 0.5))
                } else if let xNorm = step["xNorm"] as? Double, let yNorm = step["yNorm"] as? Double {
                    let x = screenFrame.minX + xNorm * screenFrame.width
                    let y = screenFrame.minY + yNorm * screenFrame.height
                    actions.append(.click(x: x, y: y))
                    actions.append(.wait(seconds: 0.5))
                }
            case "double_click":
                if let x = step["x"] as? Double, let y = step["y"] as? Double {
                    actions.append(.doubleClick(x: x, y: y))
                    actions.append(.wait(seconds: 0.5))
                }
            case "type":
                if let text = step["text"] as? String {
                    actions.append(.type(text: text))
                    actions.append(.wait(seconds: 0.3))
                }
            case "key":
                if let key = step["key"] as? String {
                    let (code, flags) = keyNameToCode(key)
                    actions.append(.keyPress(keyCode: code, flags: flags))
                    actions.append(.wait(seconds: 0.3))
                }
            case "wait":
                let secs = step["seconds"] as? Double ?? 1.0
                actions.append(.wait(seconds: secs))
            default:
                break
            }
        }
        return actions
    }

    private static func keyNameToCode(_ name: String) -> (UInt16, CGEventFlags) {
        switch name.lowercased() {
        case "return", "enter": return (36, [])
        case "tab": return (48, [])
        case "escape", "esc": return (53, [])
        case "space": return (49, [])
        case "delete", "backspace": return (51, [])
        case "cmd+a": return (0, .maskCommand)
        case "cmd+c": return (8, .maskCommand)
        case "cmd+v": return (9, .maskCommand)
        case "cmd+tab": return (48, .maskCommand)
        case "cmd+w": return (13, .maskCommand)
        case "cmd+t": return (17, .maskCommand)
        case "cmd+l": return (37, .maskCommand)
        case "cmd+space": return (49, .maskCommand)
        case "cmd+r": return (15, .maskCommand)
        case "cmd+n": return (45, .maskCommand)
        default: return (36, [])
        }
    }

    // MARK: - Convenience methods for Live Guide automation

    static func typeText(_ text: String) {
        _ = performType(text: text)
    }

    static func pressKey(named name: String) {
        let (code, flags) = keyNameToCode(name)
        _ = performKeyPress(keyCode: code, flags: flags)
    }

    static func scroll(direction: String, xNorm: Double, yNorm: Double, on screen: NSScreen) {
        let frame = screen.frame
        let x = frame.minX + CGFloat(xNorm) * frame.width
        let y = frame.maxY - CGFloat(yNorm) * frame.height
        let point = CGPoint(x: x, y: y)

        let scrollAmount: Int32 = direction == "up" ? 5 : -5

        if let moveEvent = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            moveEvent.post(tap: .cghidEventTap)
        }

        if let scrollEvent = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: scrollAmount, wheel2: 0, wheel3: 0) {
            scrollEvent.post(tap: .cghidEventTap)
        }
    }
}
