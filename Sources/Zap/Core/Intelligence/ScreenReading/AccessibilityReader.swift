import ApplicationServices
import AppKit
import Foundation

enum AccessibilityReader {
    /// Returns concatenated accessibility text for the focused window (best-effort).
    static func focusedWindowText() -> String {
        guard PermissionChecker.isAccessibilityTrusted else { return "" }
        guard let focusedEl = copyFocusedElement() else { return "" }
        let root = copyWindow(of: focusedEl) ?? focusedEl
        let deadline = Date().addingTimeInterval(0.25)
        return collectText(from: root, deadline: deadline)
    }

    /// Best-effort `(window title, app name)` lookup with three layers of
    /// fallback so the context bundle never says "App: unknown / Window:
    /// unknown" when the user has perfectly visible app and window:
    ///
    /// 1. Accessibility (richest — knows the *focused* sub-window) — needs
    ///    AX permission, which most users haven't granted on first run.
    /// 2. `NSWorkspace.frontmostApplication` — needs no permission. Always
    ///    knows the app name. Doesn't know the window title.
    /// 3. `CGWindowListCopyWindowInfo` — needs no permission. Fills in the
    ///    window title by picking the topmost on-screen window whose owner
    ///    PID matches the frontmost app.
    static func focusedWindowMetadata() -> (title: String?, appName: String?) {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let appName = frontApp?.localizedName

        if PermissionChecker.isAccessibilityTrusted,
           let focusedEl = copyFocusedElement()
        {
            let winEl = copyWindow(of: focusedEl) ?? focusedEl
            if let axTitle = copyStringAttribute(winEl, kAXTitleAttribute as CFString),
               !axTitle.isEmpty
            {
                return (axTitle, appName)
            }
        }

        // No AX permission OR AX returned nothing. Use the public window
        // list — it's restricted to on-screen windows owned by the
        // frontmost PID, then the topmost (smallest layer number) one.
        let cgTitle = frontApp.flatMap { app in
            topmostWindowTitle(forPid: app.processIdentifier)
        }
        return (cgTitle, appName)
    }

    /// Returns the title of the frontmost on-screen window for the given
    /// process, or nil if there is none / it's unnamed. Uses only the
    /// `optionOnScreenOnly` flag, which doesn't require Screen Recording
    /// permission for the *title* (only for window contents).
    private static func topmostWindowTitle(forPid pid: pid_t) -> String? {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return nil }
        let candidates = raw.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid }
        // Lower window-layer == closer to user. Layer 0 is the normal
        // application window plane.
        let sorted = candidates.sorted { lhs, rhs in
            let l = (lhs[kCGWindowLayer as String] as? Int) ?? Int.max
            let r = (rhs[kCGWindowLayer as String] as? Int) ?? Int.max
            return l < r
        }
        for w in sorted {
            if let name = w[kCGWindowName as String] as? String, !name.isEmpty {
                return name
            }
        }
        return nil
    }

    /// Returns focused window frame (best-effort) in screen coordinates.
    static func focusedWindowFrame() -> CGRect? {
        guard PermissionChecker.isAccessibilityTrusted else { return nil }
        guard let focusedEl = copyFocusedElement() else { return nil }
        let root = copyWindow(of: focusedEl) ?? focusedEl

        // Avoid kAXFrameAttribute availability issues by deriving the rect from position + size.
        guard let pos = copyPoint(from: root, attr: kAXPositionAttribute as CFString),
              let size = copySize(from: root, attr: kAXSizeAttribute as CFString)
        else { return nil }
        return CGRect(origin: pos, size: size)
    }

    // MARK: - Safe helpers

    /// Copies the system-wide focused UI element. Returns nil on failure or unexpected type.
    private static func copyFocusedElement() -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused)
        guard err == .success, let focused else { return nil }
        guard CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        return (focused as! AXUIElement) // safe after type check
    }

    /// Returns the AXWindow of an element, if present.
    private static func copyWindow(of element: AXUIElement) -> AXUIElement? {
        var window: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &window)
        guard err == .success, let window else { return nil }
        guard CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement) // safe after type check
    }

    /// AXValue → CGPoint, with strict CFGetTypeID checks. We use a per-type
    /// helper instead of a generic one because Swift's `unsafeBitCast(0, to:)`
    /// trick to allocate generic storage trips a runtime size assertion when
    /// `T` is wider than `Int` (CGPoint and CGSize both are).
    private static func copyPoint(from element: AXUIElement, attr: CFString) -> CGPoint? {
        guard let axValue = copyAXValue(from: element, attr: attr, expecting: .cgPoint) else { return nil }
        var out = CGPoint.zero
        return AXValueGetValue(axValue, .cgPoint, &out) ? out : nil
    }

    /// AXValue → CGSize. See `copyPoint` for the rationale.
    private static func copySize(from element: AXUIElement, attr: CFString) -> CGSize? {
        guard let axValue = copyAXValue(from: element, attr: attr, expecting: .cgSize) else { return nil }
        var out = CGSize.zero
        return AXValueGetValue(axValue, .cgSize, &out) ? out : nil
    }

    private static func copyAXValue(
        from element: AXUIElement,
        attr: CFString,
        expecting type: AXValueType
    ) -> AXValue? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &raw) == .success,
              let raw,
              CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        let axValue = raw as! AXValue // safe after the CFGetTypeID check
        return AXValueGetType(axValue) == type ? axValue : nil
    }

    private static func collectText(from element: AXUIElement, depth: Int = 0, deadline: Date) -> String {
        guard depth < 40, Date() < deadline else { return "" }
        var parts: [String] = []

        if let v = copyStringAttribute(element, kAXValueAttribute as CFString), !v.isEmpty {
            parts.append(v)
        }
        if let t = copyStringAttribute(element, kAXTitleAttribute as CFString), !t.isEmpty {
            parts.append(t)
        }

        var children: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
           let arr = children as? [AXUIElement]
        {
            for child in arr.prefix(200) {
                if Date() >= deadline { break }
                let sub = collectText(from: child, depth: depth + 1, deadline: deadline)
                if !sub.isEmpty { parts.append(sub) }
            }
        }

        return parts.joined(separator: "\n")
    }

    private static func copyStringAttribute(_ element: AXUIElement, _ attr: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &value) == .success else { return nil }
        if let s = value as? String { return s }
        if let attributed = value as? NSAttributedString { return attributed.string }
        return nil
    }

    // MARK: - UI Element Map (for Live Guide coordinate anchoring)

    struct UIElementInfo {
        let label: String
        let role: String
        let screenFrame: CGRect
    }

    /// Walks the focused window's AX tree and collects interactable
    /// elements (buttons, links, text fields, checkboxes, etc.) with
    /// their screen-space frames. The Live Guide prompt can then list
    /// these so the model picks a known element and we supply pixel-
    /// perfect coordinates rather than relying on the model to guess.
    static func collectInteractableElements(on screen: NSScreen, maxCount: Int = 40) -> [UIElementInfo] {
        guard PermissionChecker.isAccessibilityTrusted else { return [] }
        // Keyboard focus is Zap's while the student types in its non-activating panel, so ask the app underneath.
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return [] }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        // Electron apps (VS Code, Slack, Discord) build their accessibility tree only when asked.
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return [] }
        let root = window as! AXUIElement
        var results: [UIElementInfo] = []
        let deadline = Date().addingTimeInterval(0.3)
        collectElements(from: root, into: &results, depth: 0, deadline: deadline, maxCount: maxCount, screen: screen)
        return results
    }

    /// Frame of the control at a global top-left point in the given app. Asking the app, not the system,
    /// means our own overlay can never be the answer.
    static func elementFrame(at point: CGPoint, pid: pid_t) -> CGRect? {
        guard PermissionChecker.isAccessibilityTrusted else { return nil }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(pid), Float(point.x), Float(point.y), &hit) == .success,
              let hit,
              let pos = copyPoint(from: hit, attr: kAXPositionAttribute as CFString),
              let size = copySize(from: hit, attr: kAXSizeAttribute as CFString),
              size.width > 2, size.height > 2 else { return nil }
        return CGRect(origin: pos, size: size)
    }

    private static let interactableRoles: Set<String> = [
        "AXButton", "AXLink", "AXTextField", "AXTextArea", "AXCheckBox",
        "AXRadioButton", "AXPopUpButton", "AXComboBox", "AXMenuButton",
        "AXSlider", "AXTab", "AXMenuItem", "AXToolbar", "AXTabGroup",
        "AXIncrementor", "AXColorWell", "AXDisclosureTriangle",
        "AXSegmentedControl", "AXSwitch", "AXToggle",
    ]

    private static func collectElements(
        from element: AXUIElement,
        into results: inout [UIElementInfo],
        depth: Int,
        deadline: Date,
        maxCount: Int,
        screen: NSScreen
    ) {
        guard depth < 25, Date() < deadline, results.count < maxCount else { return }

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        let role = (roleRef as? String) ?? ""

        if interactableRoles.contains(role) {
            let title = copyStringAttribute(element, kAXTitleAttribute as CFString) ?? ""
            let desc = copyStringAttribute(element, kAXDescriptionAttribute as CFString) ?? ""
            let value = copyStringAttribute(element, kAXValueAttribute as CFString) ?? ""
            let label = [title, desc, value].filter { !$0.isEmpty }.joined(separator: " — ")

            if !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let pos = copyPoint(from: element, attr: kAXPositionAttribute as CFString),
                   let size = copySize(from: element, attr: kAXSizeAttribute as CFString),
                   size.width > 2, size.height > 2
                {
                    let frame = CGRect(origin: pos, size: size)
                    results.append(UIElementInfo(label: label, role: role, screenFrame: frame))
                }
            }
        }

        var children: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
           let arr = children as? [AXUIElement]
        {
            for child in arr.prefix(150) {
                if Date() >= deadline || results.count >= maxCount { break }
                collectElements(from: child, into: &results, depth: depth + 1, deadline: deadline, maxCount: maxCount, screen: screen)
            }
        }
    }

    /// Formats AX elements as a text block for the LLM prompt, with
    /// normalized coordinates relative to the given screen frame.
    static func elementMapForPrompt(elements: [UIElementInfo], screenFrame: CGRect) -> String {
        guard !elements.isEmpty else { return "" }
        var lines: [String] = []
        lines.append("DETECTED UI ELEMENTS (use these coordinates for precision — they are pixel-exact):")
        for (i, el) in elements.enumerated() {
            let cx = el.screenFrame.midX - screenFrame.minX
            let cy = el.screenFrame.midY - screenFrame.minY
            let screenH = screenFrame.height
            let flippedCy = screenH - cy
            let xNorm = cx / screenFrame.width
            let yNorm = flippedCy / screenFrame.height
            let shortRole = el.role.replacingOccurrences(of: "AX", with: "")
            lines.append(String(format: "  [%d] %@ \"%@\" → xNorm=%.4f yNorm=%.4f", i + 1, shortRole, el.label, xNorm, yNorm))
        }
        lines.append("If the target matches one of these elements, USE its exact xNorm/yNorm values. Only estimate coordinates visually if no element matches.")
        return lines.joined(separator: "\n")
    }
}
