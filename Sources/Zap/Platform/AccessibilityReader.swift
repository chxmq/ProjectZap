import ApplicationServices
import AppKit
import Foundation

/// Lists the front app's controls with their screen frames, for the screen tutor.
enum AccessibilityReader {

    // MARK: - Safe helpers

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

    private static func copyStringAttribute(_ element: AXUIElement, _ attr: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &value) == .success else { return nil }
        if let s = value as? String { return s }
        if let attributed = value as? NSAttributedString { return attributed.string }
        return nil
    }

    // MARK: - UI element map

    struct UIElementInfo {
        let label: String
        let screenFrame: CGRect
    }

    /// Walks the focused window's AX tree and collects interactable
    /// elements (buttons, links, text fields, checkboxes, etc.) with
    /// their screen-space frames, so the tutor can point at a known
    /// control instead of guessing coordinates.
    static func collectInteractableElements(maxCount: Int = 40) -> [UIElementInfo] {
        guard AXIsProcessTrusted() else { return [] }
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
        collectElements(from: root, into: &results, depth: 0, deadline: deadline, maxCount: maxCount)
        return results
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
        maxCount: Int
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
                    results.append(UIElementInfo(label: label, screenFrame: frame))
                }
            }
        }

        var children: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
           let arr = children as? [AXUIElement]
        {
            for child in arr.prefix(150) {
                if Date() >= deadline || results.count >= maxCount { break }
                collectElements(from: child, into: &results, depth: depth + 1, deadline: deadline, maxCount: maxCount)
            }
        }
    }

}
