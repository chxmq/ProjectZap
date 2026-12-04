import Cocoa
import ApplicationServices

/// Reads the AXUIElement tree of the app the user is working in.
/// `@unchecked Sendable`: the tree walk runs on a background queue, but the only
/// mutable state (`targetElementCache`) is written/read on the main actor, and
/// the walk itself uses only locals + thread-safe AX APIs.
final class AXTreeReader: @unchecked Sendable {
    static let shared = AXTreeReader()

    private init() {}

    /// Roles we consider "interactive" and worth surfacing to the finder.
    /// Includes AXStaticText / AXRow / AXCell because AX-hostile apps (notably
    /// System Settings) expose sidebar/list items as static text inside rows
    /// rather than as buttons.
    private static let interactiveRoles: Set<String> = [
        "AXButton", "AXMenuItem", "AXTextField", "AXTextArea", "AXCheckBox",
        "AXRadioButton", "AXPopUpButton", "AXComboBox",
        "AXTab", "AXCell", "AXLink", "AXMenuButton", "AXToolbarButton",
        "AXMenuBarItem", "AXStaticText", "AXRow",
        // Icon-only controls (paperclip, +, gear, share) very often render as
        // AXImage carrying an AXDescription/AXHelp — "textless" to the eye but
        // NAMED in the tree. Extraction still requires a label, so decorative
        // images are dropped; only meaningful icons surface.
        "AXImage"
    ]

    /// Subroles to ALWAYS skip — window chrome the user should never be pointed
    /// at (the red/yellow/green traffic-light buttons, full-screen control).
    private static let excludedSubroles: Set<String> = [
        "AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"
    ]

    /// Broader role set for system UI (Dock, menu-bar extras), where targets are
    /// icons exposed as AXDockItem / AXImage with a title or description.
    private static let systemRoles: Set<String> = [
        "AXDockItem", "AXButton", "AXMenuBarItem", "AXImage",
        "AXMenuItem", "AXStaticText"
    ]

    /// Bundle IDs of system processes that own UI outside the frontmost app
    /// (Dock icons, menu-bar extras). These never become the "active app" so
    /// they must be read explicitly.
    private static let systemUIBundleIDs = [
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.systemuiserver"
    ]

    /// Per-locate cache of the target app's element tree. One `resolve()` runs
    /// several searches (anchor, label, description) that each want the SAME
    /// tree, and the screen is static during a read-only detection pass — so we
    /// read it ONCE and reuse. On a slow app (Mail) this turns three 2.5s tree
    /// walks into one. `prewarmTargetElements()` refreshes it at the start of
    /// each locate so it never goes stale across steps.
    private var targetElementCache: (pid: pid_t, elements: [AXElementInfo])?

    /// Dedicated thread for the (slow, cross-process) AX tree walk so it NEVER
    /// runs on the main thread — a huge/slow app (Mail) must not freeze the UI.
    private let axReadQueue = DispatchQueue(label: "zap.ax.treeread", qos: .userInitiated)

    /// Read the target app's element tree OFF the main thread and cache it, so
    /// the synchronous getTargetAppElements() calls in the same resolve return
    /// instantly and the UI stays responsive during the (up to 2.5s) walk. Call
    /// once at the start of each locate; it always refreshes (fresh per step).
    /// @MainActor: the pid and the cache are written on main; only the walk runs on axReadQueue.
    @MainActor
    func prewarmTargetElements() async {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { targetElementCache = nil; return }
        let els: [AXElementInfo] = await withCheckedContinuation { cont in
            axReadQueue.async {
                cont.resume(returning: self.elements(forPID: pid, roles: Self.interactiveRoles))
            }
        }
        targetElementCache = (pid, els)
    }

    /// Returns the AX element tree of the *target* app — the app the user is
    /// actually working in, not Zap. This is what guidance should use.
    func getTargetAppElements() -> [AXElementInfo] {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return [] }
        if let c = targetElementCache, c.pid == pid { return c.elements }
        let els = elements(forPID: pid, roles: Self.interactiveRoles)
        targetElementCache = (pid, els)
        return els
    }

    /// Focused DEEP search for an element by its accessible NAME. The normal read
    /// caps at depth 14 + a time budget, so a control buried deep in a web app's
    /// DOM — Gmail's compose-toolbar paperclip, whose aria-label is "Attach
    /// files" — is never collected, even though the browser exposes that name for
    /// free. When we KNOW the name (a cached working label, or the planner's own
    /// label), this walks deeper (≤28) but prunes hard to elements whose label
    /// actually contains that name, so it stays cheap even in a huge tree. This is
    /// the free/private/pixel-exact path for web icons — far more reliable than
    /// naming a 30px glyph with vision. Off the main thread; returns the smallest
    /// clickable match inside `restrictRect`, or nil.
    private static let deepStopWords: Set<String> =
        ["the", "a", "an", "to", "of", "in", "on", "and", "or", "for", "icon", "button", "click"]
    private static let deepClickableRoles: Set<String> =
        ["AXButton", "AXMenuItem", "AXCheckBox", "AXLink", "AXRadioButton",
         "AXImage", "AXMenuButton", "AXPopUpButton"]

    @MainActor // reads the target pid on main, where TargetAppTracker writes it
    func deepFindByName(_ name: String, restrictRect: CGRect? = nil, preferRect: CGRect? = nil) async -> AXElementInfo? {
        let words = name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 && !Self.deepStopWords.contains($0) }
        guard !words.isEmpty else { return nil }
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return nil }
        return await withCheckedContinuation { cont in
            axReadQueue.async {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.5)
                var hits: [AXElementInfo] = []
                let deadline = Date().addingTimeInterval(0.9)
                self.deepCollectByName(app, depth: 0, words: words, restrict: restrictRect,
                                       results: &hits, deadline: deadline)
                let best = Self.pickDeepMatch(hits, words: words, preferRect: preferRect)
                if let b = best {
                    DebugLogger.log("AX", "DEEP name search '\(name)' → \(b.role) '\(b.title.isEmpty ? b.description : b.title)' at (\(Int(b.center.x)),\(Int(b.center.y)))")
                } else {
                    DebugLogger.log("AX", "DEEP name search '\(name)' → no match (walked deep, name not in tree)")
                }
                cont.resume(returning: best)
            }
        }
    }

    /// The element the name names: not one where the name follows an action word ("Start video
    /// call with Sai RVCE" is a call button, not Sai's chat). Then the one inside the step's
    /// region, a clickable role, and the smallest box (the icon itself, not a container that
    /// carries the same name).
    static func pickDeepMatch(_ hits: [AXElementInfo], words: [String], preferRect: CGRect?) -> AXElementInfo? {
        let named = hits.filter { !nameFollowsAction(words, in: $0.title.isEmpty ? $0.description : $0.title) }
        func rank(_ e: AXElementInfo) -> (Int, Int, CGFloat) {
            ((preferRect?.contains(e.center) ?? true) ? 0 : 1,
             deepClickableRoles.contains(e.role) ? 0 : 1,
             e.frame.width * e.frame.height)
        }
        return named.min { rank($0) < rank($1) }
    }

    private static let deepActionWords: Set<String> = [
        "call", "video", "voice", "audio", "facetime", "delete", "remove", "block", "report",
        "mute", "archive", "leave", "exit", "clear", "share", "forward"]

    /// True when an action word comes before the name in the label ("video call with sai").
    static func nameFollowsAction(_ words: [String], in label: String) -> Bool {
        let tokens = label.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard let first = words.first, let at = tokens.firstIndex(where: { $0.hasPrefix(first) }) else { return false }
        return tokens[..<at].contains { deepActionWords.contains($0) }
    }

    private func deepCollectByName(_ element: AXUIElement, depth: Int, words: [String],
                                   restrict: CGRect?, results: inout [AXElementInfo], deadline: Date) {
        guard depth < 28, results.count < 40, Date() < deadline else { return }
        let title = copyStringAttribute(element, kAXTitleAttribute)
        let desc = copyStringAttribute(element, kAXDescriptionAttribute)
        let help = copyStringAttribute(element, kAXHelpAttribute)
        let identRaw = copyStringAttribute(element, "AXIdentifier")
        let hay = "\(title) \(desc) \(help) \(identRaw)".lowercased()
        if !hay.trimmingCharacters(in: .whitespaces).isEmpty, words.allSatisfy({ hay.contains($0) }) {
            let frame = copyFrame(element)
            let center = CGPoint(x: frame.midX, y: frame.midY)
            if frame.width > 1, frame.height > 1,
               (restrict?.insetBy(dx: -8, dy: -8).contains(center) ?? true) {
                results.append(AXElementInfo(
                    role: copyStringAttribute(element, kAXRoleAttribute),
                    title: title, description: desc, helpText: help,
                    value: copyStringAttribute(element, kAXValueAttribute),
                    frame: frame, center: center, axElement: element,
                    identifier: AXElementInfo.meaningfulIdentifier(identRaw)))
            }
        }
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        if let arr = children as? [AXUIElement] {
            for child in arr {
                if Date() >= deadline { return }
                deepCollectByName(child, depth: depth + 1, words: words,
                                  restrict: restrict, results: &results, deadline: deadline)
            }
        }
    }

    /// Returns labelled elements from system UI processes (Dock, menu-bar extras).
    /// These own things like the Trash / app icons in the Dock, which never
    /// appear in the frontmost app's AX tree.
    func getSystemUIElements() -> [AXElementInfo] {
        var result: [AXElementInfo] = []
        for bundleID in Self.systemUIBundleIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                result += elements(forPID: app.processIdentifier, roles: Self.systemRoles)
            }
        }
        DebugLogger.log("AX", "system UI elements=\(result.count)")
        return result
    }

    private func elements(forPID pid: pid_t, roles: Set<String>) -> [AXElementInfo] {
        let appElement = AXUIElementCreateApplication(pid)
        // CAP EACH cross-process AX call. The default has effectively no timeout,
        // so ONE busy/unresponsive app (Mail with a big mailbox) can hang a
        // single AXUIElementCopyAttributeValue for seconds — and the walk makes
        // thousands, freezing the MAIN THREAD (and the whole app: the panel
        // wouldn't open, Esc was laggy) for ~20s. 0.5s per call keeps a hung app
        // from stalling us; a responsive app answers in <5ms so this is a no-op.
        AXUIElementSetMessagingTimeout(appElement, 0.5)
        var elements: [AXElementInfo] = []
        // PRIORITY PASS: collect the TOOLBAR(s) first. On a huge/slow app (Mail)
        // the budgeted full walk is depth-first and spends its whole budget on
        // the message list before ever reaching the toolbar — so named toolbar
        // icons (Archive, Reply, Flag…) were never seen. The toolbar is tiny, so
        // grabbing it up front guarantees those buttons are always available.
        collectToolbars(appElement, roles: roles, results: &elements)
        // Plus a total wall-clock budget so even many slow-but-not-hung calls
        // can't blow past a couple of seconds — bail with whatever we have.
        let deadline = Date().addingTimeInterval(2.5)
        traverseElement(appElement, depth: 0, roles: roles, results: &elements, deadline: deadline)
        if Date() >= deadline {
            DebugLogger.log("AX", "tree walk hit the 2.5s budget — returning \(elements.count) elements (app slow/huge)")
        }
        // Dedup: a toolbar button may be collected by both passes. Same role at
        // the same frame = the same element.
        var seen = Set<String>()
        elements = elements.filter { e in
            let k = "\(e.role)|\(Int(e.frame.minX))|\(Int(e.frame.minY))|\(Int(e.frame.width))|\(Int(e.frame.height))"
            return seen.insert(k).inserted
        }
        return elements
    }

    /// Find the target app's toolbar(s) — a small, high-value subtree that holds
    /// the visible action icons — and collect their buttons FIRST, before the
    /// budgeted full walk that a big app can exhaust on its content list.
    private func collectToolbars(_ app: AXUIElement, roles: Set<String>, results: inout [AXElementInfo]) {
        var winsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &winsRef)
        let windows = (winsRef as? [AXUIElement]) ?? []
        for win in windows {
            findToolbars(in: win, depth: 0, roles: roles, results: &results)
        }
    }

    /// Shallow search (≤5 deep) for AXToolbar under `el`; each found toolbar is
    /// traversed fully (it's small) with a tight 1s budget of its own.
    private func findToolbars(in el: AXUIElement, depth: Int, roles: Set<String>, results: inout [AXElementInfo]) {
        guard depth < 5 else { return }
        if copyStringAttribute(el, kAXRoleAttribute) == "AXToolbar" {
            traverseElement(el, depth: 0, roles: roles, results: &results,
                            deadline: Date().addingTimeInterval(1.0))
            return
        }
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef)
        for child in (childrenRef as? [AXUIElement]) ?? [] {
            findToolbars(in: child, depth: depth + 1, roles: roles, results: &results)
        }
    }

    /// True if the target app currently shows a real scrollable area — used to
    /// decide whether a "scroll to find it" prompt makes sense (it does NOT for
    /// menus, the menu bar, or small dialogs that can't scroll).
    func targetHasScrollArea() -> Bool {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return false }
        let found = containsScrollArea(AXUIElementCreateApplication(pid), depth: 0)
        DebugLogger.log("AX", "targetHasScrollArea=\(found)")
        return found
    }

    private func containsScrollArea(_ element: AXUIElement, depth: Int) -> Bool {
        guard depth < 12 else { return false }
        let role = copyStringAttribute(element, kAXRoleAttribute)
        if role == "AXScrollArea" || role == "AXScrollBar" {
            let f = copyFrame(element)
            if f.width > 80 && f.height > 120 { return true } // a real, sizeable scroll area
        }
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        if let arr = children as? [AXUIElement] {
            for child in arr where containsScrollArea(child, depth: depth + 1) { return true }
        }
        return false
    }

    /// Frame (AX/top-left coords) of the target app's focused window, else its
    /// main window. Used to validate that a "dialog"-region hit lands inside the
    /// active window rather than somewhere else on screen.
    func targetFocusedWindowFrame() -> CGRect? {
        guard let window = focusedTargetWindow() else { return nil }
        let frame = copyFrame(window)
        return frame.width > 1 && frame.height > 1 ? frame : nil
    }

    /// The target app's focused window (else its main window), or nil.
    private func focusedTargetWindow() -> AXUIElement? {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return nil }
        let app = AXUIElementCreateApplication(pid)
        return Self.copyElementAttribute(app, kAXFocusedWindowAttribute)
            ?? Self.copyElementAttribute(app, kAXMainWindowAttribute)
    }

    /// Frame (AX coords) of the web-page CONTENT area of the target browser's
    /// focused window. Exact when the engine exposes an AXWebArea; otherwise
    /// the window frame minus the top chrome strip (tab bar + toolbar). In the
    /// fallback case the page isn't in the AX tree AT ALL, so everything the
    /// tree can see above the strip is chrome and nothing real gets excluded.
    /// Used by CoordinateResolver to keep web-content steps from matching
    /// browser chrome (tab titles, bookmarks, the address bar).
    func targetWebContentFrame() -> CGRect? {
        guard let window = focusedTargetWindow() else { return nil }
        if let web = largestWebArea(in: window, depth: 0), web.width > 200, web.height > 150 {
            DebugLogger.log("AX", "AXWebArea found \(Int(web.width))x\(Int(web.height))")
            return web
        }
        let frame = copyFrame(window)
        guard frame.width > 1, frame.height > 1 else { return nil }
        let chromeStrip: CGFloat = 80
        DebugLogger.log("AX", "no AXWebArea — approximating web content as window minus \(Int(chromeStrip))pt chrome strip")
        return CGRect(x: frame.minX, y: frame.minY + chromeStrip,
                      width: frame.width, height: max(0, frame.height - chromeStrip))
    }

    /// The URL of the frontmost browser's focused web page. Chrome/Safari expose
    /// it on the AXWebArea as "AXURL". This tells the planner WHICH site the user
    /// is already on (mail.google.com, docs.google.com…) so it doesn't add "open
    /// a tab / search for the site" steps when they're already there. nil for
    /// non-browsers or when no URL is exposed.
    func targetWebURL() -> String? {
        guard TargetAppTracker.shared.isBrowser, let window = focusedTargetWindow() else { return nil }
        // The window's AXDocument is the ACTIVE TAB's URL — the most reliable
        // source across Chrome/Safari. Try it first: reading only the first web
        // area's AXURL breaks on iframe-heavy pages (e.g. AI Studio), where that
        // frame is an embed, not the tab, so the URL-wait never matched.
        if let doc = urlString(from: window, attribute: "AXDocument") { return doc }
        // Fall back to scanning web areas for an AXURL that yields a real URL.
        if let web = firstWebAreaElement(in: window, depth: 0),
           let u = urlString(from: web, attribute: "AXURL") { return u }
        return nil
    }

    /// Reads a URL-valued AX attribute (AXDocument / AXURL), which may bridge to
    /// URL or arrive as a plain string.
    private func urlString(from element: AXUIElement, attribute: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let value = ref else { return nil }
        if let url = value as? URL { return url.absoluteString }
        if let s = value as? String, s.contains("://") || s.contains(".") { return s }
        return nil
    }

    /// First AXWebArea ELEMENT under `element` (sibling of largestWebArea, which
    /// returns only a frame). Does not descend into a web area.
    private func firstWebAreaElement(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 12 else { return nil }
        if copyStringAttribute(element, kAXRoleAttribute) == "AXWebArea" { return element }
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
        for child in (childrenRef as? [AXUIElement]) ?? [] {
            if let hit = firstWebAreaElement(in: child, depth: depth + 1) { return hit }
        }
        return nil
    }

    /// The largest AXWebArea frame under `element` (browsers can host several —
    /// the page, DevTools, extension popups). Does not descend INTO a web area.
    private func largestWebArea(in element: AXUIElement, depth: Int) -> CGRect? {
        guard depth < 12 else { return nil }
        if copyStringAttribute(element, kAXRoleAttribute) == "AXWebArea" {
            let f = copyFrame(element)
            return (f.width > 1 && f.height > 1) ? f : nil
        }
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
        guard let children = childrenRef as? [AXUIElement] else { return nil }
        var best: CGRect?
        for child in children {
            if let f = largestWebArea(in: child, depth: depth + 1),
               best == nil || f.width * f.height > best!.width * best!.height {
                best = f
            }
        }
        return best
    }

    /// Frame (AX coords) of a modal surface in the target app — a sheet,
    /// dialog, or system alert — if one is currently up. Used to hard-restrict
    /// detection to the modal's contents (a confirmation's "Empty Bin" button
    /// vs the toolbar "Empty" behind it). Returns nil when there is no modal so
    /// menu-bar / dropdown targets aren't filtered.
    ///
    /// Detects BOTH styles: a sheet attached to a window (via kAXSheetsAttribute
    /// — how Finder's "Empty the Trash?" confirmation appears) and a standalone
    /// dialog window (subrole AXDialog / AXSystemDialog).
    func targetFocusedDialogFrame() -> CGRect? {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return nil }
        let app = AXUIElementCreateApplication(pid)

        // Any window's attached sheet wins first (it's modal over its parent).
        var winsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &winsRef)
        let windows = (winsRef as? [AXUIElement]) ?? []
        for win in windows {
            var sheetsRef: CFTypeRef?
            // No kAXSheetsAttribute constant in the SDK — the attribute is "AXSheets".
            AXUIElementCopyAttributeValue(win, "AXSheets" as CFString, &sheetsRef)
            if let sheet = (sheetsRef as? [AXUIElement])?.first {
                let f = copyFrame(sheet)
                if f.width > 1, f.height > 1 {
                    DebugLogger.log("AX", "modal sheet detected \(Int(f.width))x\(Int(f.height))")
                    return f
                }
            }
        }

        // Else a standalone dialog window (focused, else any).
        let candidates = [Self.copyElementAttribute(app, kAXFocusedWindowAttribute)].compactMap { $0 } + windows
        for win in candidates {
            let role = copyStringAttribute(win, kAXRoleAttribute)
            let subrole = copyStringAttribute(win, kAXSubroleAttribute)
            if role == "AXSheet" || subrole == "AXDialog" || subrole == "AXSystemDialog" || subrole == "AXSheet" {
                let f = copyFrame(win)
                if f.width > 1, f.height > 1 {
                    DebugLogger.log("AX", "modal dialog detected \(Int(f.width))x\(Int(f.height))")
                    return f
                }
            }
        }
        return nil
    }

    /// The focused modal/sheet ELEMENT (not just its frame). Searching this
    /// element's SUBTREE excludes controls that sit behind the modal but overlap
    /// its rectangle — which a rect filter alone cannot do.
    func targetFocusedDialogElement() -> AXUIElement? {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var winsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &winsRef)
        let windows = (winsRef as? [AXUIElement]) ?? []
        for win in windows {
            var sheetsRef: CFTypeRef?
            AXUIElementCopyAttributeValue(win, "AXSheets" as CFString, &sheetsRef)
            if let sheet = (sheetsRef as? [AXUIElement])?.first {
                let f = copyFrame(sheet)
                if f.width > 1, f.height > 1 { return sheet }
            }
        }
        let candidates = [Self.copyElementAttribute(app, kAXFocusedWindowAttribute)].compactMap { $0 } + windows
        for win in candidates {
            let role = copyStringAttribute(win, kAXRoleAttribute)
            let subrole = copyStringAttribute(win, kAXSubroleAttribute)
            if role == "AXSheet" || subrole == "AXDialog" || subrole == "AXSystemDialog" || subrole == "AXSheet" {
                let f = copyFrame(win)
                if f.width > 1, f.height > 1 { return win }
            }
        }
        return nil
    }

    /// First element whose role is in `roles`, anywhere under `root`'s subtree.
    /// Used to grab THE control of a kind (e.g. the one AXSlider) inside a modal,
    /// where matching by name would hit a same-named control behind it.
    func firstElementOfRole(_ roles: [String], under root: AXUIElement) -> AXElementInfo? {
        guard !roles.isEmpty else { return nil }
        var found: AXElementInfo?
        func walk(_ el: AXUIElement, depth: Int) {
            if found != nil || depth > 20 { return }
            let role = copyStringAttribute(el, kAXRoleAttribute)
            if roles.contains(role) {
                let frame = copyFrame(el)
                if frame.width > 1, frame.height > 1 {
                    found = AXElementInfo(
                        role: role,
                        title: copyStringAttribute(el, kAXTitleAttribute),
                        description: copyStringAttribute(el, kAXDescriptionAttribute),
                        helpText: copyStringAttribute(el, kAXHelpAttribute),
                        value: copyStringAttribute(el, kAXValueAttribute),
                        frame: frame, center: CGPoint(x: frame.midX, y: frame.midY),
                        axElement: el,
                        identifier: AXElementInfo.meaningfulIdentifier(copyStringAttribute(el, "AXIdentifier")))
                    return
                }
            }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children)
            for child in (children as? [AXUIElement]) ?? [] {
                walk(child, depth: depth + 1)
                if found != nil { return }
            }
        }
        walk(root, depth: 0)
        return found
    }

    /// The interactive element under an AX-global point — hit-testing via the
    /// system-wide AX element. Walks UP from the deepest hit to the nearest
    /// ancestor with a usable label, so clicking a button's inner text still
    /// returns the button. Used to LEARN from user clicks: when the user
    /// clicks somewhere other than where Zap pointed and the screen then
    /// changes, that element was the real target.
    func elementAt(axPoint: CGPoint) -> AXElementInfo? {
        let system = AXUIElementCreateSystemWide()
        var ref: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(axPoint.x), Float(axPoint.y), &ref) == .success,
              var element = ref else { return nil }

        for _ in 0..<4 {
            let role = copyStringAttribute(element, kAXRoleAttribute)
            let title = copyStringAttribute(element, kAXTitleAttribute)
            let desc = copyStringAttribute(element, kAXDescriptionAttribute)
            let value = copyStringAttribute(element, kAXValueAttribute)
            if !title.isEmpty || !desc.isEmpty || (!value.isEmpty && role == "AXStaticText") {
                let frame = copyFrame(element)
                return AXElementInfo(
                    role: role, title: title, description: desc,
                    helpText: copyStringAttribute(element, kAXHelpAttribute),
                    value: value, frame: frame,
                    center: CGPoint(x: frame.midX, y: frame.midY),
                    axElement: element
                )
            }
            guard let parent = Self.copyElementAttribute(element, kAXParentAttribute) else { break }
            element = parent
        }
        return nil
    }

    /// An element's current frame, or nil once the element is gone (closed, re-rendered).
    func liveFrame(of element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success else { return nil }
        return copyFrame(element)
    }

    /// Whether something else sits on top of `target` at `point`: another app's window, a
    /// pop-up, an ad, a cookie banner, a sticky header, or a row scrolled out of view. The
    /// element hit must be the target, inside it, or a container above it (hit-testing often
    /// stops at a container). When the hit test fails, it answers false: never block on a guess.
    func isCovered(_ target: AXUIElement, at point: CGPoint) -> Bool {
        var ref: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &ref) == .success,
              let hit = ref else { return false }
        var hitPID: pid_t = 0
        var targetPID: pid_t = 0
        AXUIElementGetPid(hit, &hitPID)
        AXUIElementGetPid(target, &targetPID)
        if hitPID == ProcessInfo.processInfo.processIdentifier { return false } // Zap's own overlay
        let covered = hitPID != targetPID
            || !(Self.ancestors(of: hit, include: target, depth: 8) || Self.ancestors(of: target, include: hit, depth: 40))
        if covered {
            DebugLogger.log("COVER", "on top: \(copyStringAttribute(hit, kAXRoleAttribute)) '\(copyStringAttribute(hit, kAXDescriptionAttribute).prefix(40))' pid \(hitPID) (target pid \(targetPID))")
        }
        return covered
    }

    private static func ancestors(of start: AXUIElement, include other: AXUIElement, depth: Int) -> Bool {
        var element = start
        for _ in 0...depth {
            if CFEqual(element, other) { return true }
            guard let parent = copyElementAttribute(element, kAXParentAttribute) else { return false }
            element = parent
        }
        return false
    }

    /// Whether an element is an ON/selected toggle (radio button, checkbox,
    /// tab, or a toolbar button that acts as a toggle). Returns nil when the
    /// element isn't a toggle or its state is unreadable. Used to skip a
    /// "click to open/show X" step when X is ALREADY open — clicking an
    /// already-selected toggle turns it back OFF (Pages' Format button closed
    /// the panel it was supposed to open).
    func isToggleOn(_ element: AXUIElement) -> Bool? {
        // Any role counts (a plain AXButton can toggle, e.g. an inspector
        // button) — trusted only when it actually exposes a 0/1 value.
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success,
              let value = valueRef else { return nil }

        if let n = value as? Int { return n != 0 }
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.intValue != 0 }
        return nil
    }

    /// A cheap fingerprint of the target app's visible state: app name, window
    /// count, focused-window title, and whether a sheet/dialog is up. Comparing
    /// it before/after an action answers "did that click visibly DO anything?"
    /// without a screenshot. (Deliberately coarse — content edits inside a
    /// window don't change it, which is fine: it's a navigation signal.)
    func targetScreenSignature() -> String {
        let windows = targetWindowList()
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        var focusedTitle = ""
        if let pid = pid,
           let window = Self.copyElementAttribute(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute) {
            focusedTitle = copyStringAttribute(window, kAXTitleAttribute)
        }
        let sheet = targetFocusedDialogFrame() != nil
        // Opening a menu is a real screen change but adds no window — without
        // this, clicking "Insert" (menu drops down) looked like "nothing
        // happened" to the verification signal.
        let menu = targetHasOpenMenu()
        return "\(TargetAppTracker.shared.targetName)|\(windows.count)|\(focusedTitle)|\(sheet)|\(menu)"
    }

    /// True when the target app currently has an open menu (a menu-bar menu
    /// dropped down, or a context menu). Cheap: only inspects the menu bar's
    /// immediate children for a selected item, not the whole tree.
    func targetHasOpenMenu() -> Bool {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return false }
        let app = AXUIElementCreateApplication(pid)

        guard let menuBar = Self.copyElementAttribute(app, kAXMenuBarAttribute) else { return false }

        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenRef)
        guard let items = childrenRef as? [AXUIElement] else { return false }

        for item in items {
            // An OPEN menu shows up as a child AXMenu of the menu-bar item.
            // (kAXSelectedAttribute alone misses it — that's why clicking
            // "Format" logged "screen unchanged" while its menu was open.)
            var childrenRef: CFTypeRef?
            AXUIElementCopyAttributeValue(item, kAXChildrenAttribute as CFString, &childrenRef)
            if let menus = childrenRef as? [AXUIElement],
               menus.contains(where: { copyStringAttribute($0, kAXRoleAttribute) == "AXMenu" }) {
                return true
            }
            var selectedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(item, kAXSelectedAttribute as CFString, &selectedRef) == .success,
               let selected = selectedRef as? Bool, selected {
                return true
            }
        }
        return false
    }

    /// Every window of the target app with its frame (AX coords) and subrole.
    /// This is how new windows are identified REGARDLESS of app style: whether
    /// an app opens a standard window (AXStandardWindow), a dialog (AXDialog),
    /// a sheet, or a floating panel, it always appears in kAXWindowsAttribute
    /// with an authoritative frame. Diffing this list before/after a click
    /// reveals "the window that just opened" and its exact borders.
    func targetWindowList() -> [(element: AXUIElement, frame: CGRect, subrole: String)] {
        let pid = TargetAppTracker.shared.targetPID
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid = pid else { return [] }
        let app = AXUIElementCreateApplication(pid)

        var winsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &winsRef)
        guard let wins = winsRef as? [AXUIElement] else { return [] }
        return wins.compactMap { w in
            let f = copyFrame(w)
            guard f.width > 40, f.height > 40 else { return nil }
            return (w, f, copyStringAttribute(w, kAXSubroleAttribute))
        }
    }

    /// Hard cap on collected elements. Huge trees (Xcode, browsers with many
    /// tabs) can hold tens of thousands of nodes; walking them all stalls
    /// every locate for seconds and floods the scorer with noise. The first
    /// ~800 interactive elements cover everything visible on one screen.
    private static let maxElements = 800

    /// Recursively walks the AX tree, collecting interactive elements.
    /// `deadline` is a hard wall-clock budget — a huge/slow tree (Mail) must
    /// never freeze the main thread, so we bail with a partial result.
    private func traverseElement(_ element: AXUIElement, depth: Int, roles: Set<String>,
                                 results: inout [AXElementInfo], deadline: Date) {
        guard depth < 14 else { return } // Max depth to avoid runaway recursion
        guard results.count < Self.maxElements else { return }
        guard Date() < deadline else { return }  // out of time — return what we have

        let roleStr = copyStringAttribute(element, kAXRoleAttribute)
        let subroleStr = copyStringAttribute(element, kAXSubroleAttribute)
        let titleStr = copyStringAttribute(element, kAXTitleAttribute)
        let descStr = copyStringAttribute(element, kAXDescriptionAttribute)
        let helpStr = copyStringAttribute(element, kAXHelpAttribute)
        let valueStr = copyStringAttribute(element, kAXValueAttribute)
        // Developer-assigned identifier ("attachButton") — frequently the only
        // name a textless icon carries. Junk (UUIDs, _NS internals) filtered.
        let identStr = AXElementInfo.meaningfulIdentifier(
            copyStringAttribute(element, "AXIdentifier"))

        let frame = copyFrame(element)
        let center = CGPoint(x: frame.midX, y: frame.midY)

        let isInteractive = roles.contains(roleStr)
        let hasLabel = !titleStr.isEmpty || !descStr.isEmpty || !helpStr.isEmpty
            || !valueStr.isEmpty || !identStr.isEmpty
        let isWindowChrome = Self.excludedSubroles.contains(subroleStr)

        // AXStaticText is included for AX-hostile apps (System Settings sidebar),
        // but body/paragraph text would flood candidates and slow things down —
        // only keep SHORT, label-like static text.
        var staticTextTooLong = false
        if roleStr == "AXStaticText" {
            let label = titleStr.isEmpty ? valueStr : titleStr
            staticTextTooLong = label.count > 40
        }

        if isInteractive && hasLabel && !isWindowChrome && !staticTextTooLong {
            results.append(AXElementInfo(
                role: roleStr,
                title: titleStr,
                description: descStr,
                helpText: helpStr,
                value: valueStr,
                frame: frame,
                center: center,
                axElement: element,
                identifier: identStr
            ))
        }

        // Recurse into children.
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        if let childArray = children as? [AXUIElement] {
            for child in childArray {
                if Date() >= deadline { return }   // stop mid-loop on a wide/slow node
                traverseElement(child, depth: depth + 1, roles: roles, results: &results, deadline: deadline)
            }
        }
    }

    // MARK: - Attribute helpers

    private func copyStringAttribute(_ element: AXUIElement, _ attribute: String) -> String {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return "" }
        return (value as? String) ?? ""
    }

    /// An element-valued attribute (parent, focused window, menu bar), or nil when
    /// the read fails or returns another type. CF casts never check the type, so
    /// both are checked here before casting.
    static func copyElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement) // safe after the CFGetTypeID check
    }

    /// The element's frame, or .zero for any part that cannot be read.
    func copyFrame(_ element: AXUIElement) -> CGRect {
        func axValue(_ attribute: String) -> AXValue? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            return (value as! AXValue) // safe after the CFGetTypeID check
        }
        var cgPosition = CGPoint.zero
        var cgSize = CGSize.zero
        if let pos = axValue(kAXPositionAttribute) {
            AXValueGetValue(pos, .cgPoint, &cgPosition)
        }
        if let sz = axValue(kAXSizeAttribute) {
            AXValueGetValue(sz, .cgSize, &cgSize)
        }
        return CGRect(origin: cgPosition, size: cgSize)
    }
}

/// Data model for a single accessibility element.
// AXUIElement is a thread-safe CFType and every field is immutable after
// construction, so an AXElementInfo is safe to hand from the background AX-read
// thread back to the main actor.
struct AXElementInfo: @unchecked Sendable {
    let role: String
    let title: String
    let description: String
    let helpText: String
    let value: String
    let frame: CGRect
    let center: CGPoint
    let axElement: AXUIElement
    /// Developer-assigned AXIdentifier ("attachButton", "sendMessage") —
    /// often the ONLY name a textless icon has. Humanized for matching.
    var identifier: String = ""

    /// All text fields combined — used for scoring.
    var allText: String {
        [role, title, description, helpText, value, Self.humanizeIdentifier(identifier)]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    /// "attachFileButton" / "attach-file_button" → "attach file button".
    static func humanizeIdentifier(_ id: String) -> String {
        guard !id.isEmpty else { return "" }
        var s = id.replacingOccurrences(of: #"([a-z0-9])([A-Z])"#, with: "$1 $2",
                                        options: .regularExpression)
        s = s.replacingOccurrences(of: #"[-_.:]+"#, with: " ", options: .regularExpression)
        return s.lowercased().trimmingCharacters(in: .whitespaces)
    }

    /// Filters out machine junk (UUIDs, long hex, _NS internals) so only
    /// human-meaningful identifiers are used for matching.
    static func meaningfulIdentifier(_ id: String) -> String {
        let t = id.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 48,
              t.rangeOfCharacter(from: .letters) != nil,
              !t.hasPrefix("_NS"), !t.hasPrefix("NSAuto"),
              t.range(of: #"^[0-9a-fA-F-]{16,}$"#, options: .regularExpression) == nil
        else { return "" }
        return t
    }
}
