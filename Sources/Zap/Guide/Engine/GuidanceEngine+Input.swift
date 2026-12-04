import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

/// Click and key monitors that advance a step when the learner does it.
extension GuidanceEngine {
    // MARK: - Click-to-advance

    /// Advances on ANY left-click (used for steps the guide can't point to
    /// but the user can click themselves, e.g. a search result). After the click it
    /// waits `bufferSeconds` so the next screen can load before the next prompt.
    func installAnyClickAdvance(forStep stepIndex: Int, bufferSeconds: Double) {
        removeClickMonitor()
        clickObserverId = KeyEventTap.shared.addClickObserver { [weak self] axPoint, _ in
            Task { @MainActor in
                guard let self = self, self.isRunning, self.state == .showing,
                      self.currentStepIndex == stepIndex,
                      !self.clickIsOnZapUI(axPoint) else { return }
                self.removeClickMonitor()
                DebugLogger.log("ENGINE", "any-click sensed → advancing step \(stepIndex + 1) after \(bufferSeconds)s buffer")
                self.stepEnd = "you clicked your choice"
                self.snapshotWindows()
                OverlayWindowController.shared.hideDot()
                try? await Task.sleep(nanoseconds: UInt64(bufferSeconds * 1_000_000_000))
                guard self.isRunning, self.currentStepIndex == stepIndex else { return }
                await self.executeStep(index: stepIndex + 1)
            }
        }
    }

    /// The "never wrong, always learning" safety net. When EVERY layer misses we
    /// describe the target in words and ask the user to click it. That click is
    /// ground truth — so unlike `installAnyClickAdvance` (which just advances),
    /// this LEARNS from it: caches the clicked control's label and remembers the
    /// icon pixels + location, so next time the guide points at it exactly.
    /// Advances on any click regardless, so the user is never stuck; only learns
    /// when the click stayed in the app and landed on a real element.
    func installDescribeClickAdvance(forStep stepIndex: Int, bufferSeconds: Double) {
        removeClickMonitor()
        let appBefore = TargetAppTracker.shared.targetName
        clickObserverId = KeyEventTap.shared.addClickObserver { [weak self] axPoint, _ in
            Task { @MainActor in
                guard let self = self, self.isRunning, self.state == .showing,
                      self.currentStepIndex == stepIndex,
                      !self.clickIsOnZapUI(axPoint) else { return }
                self.removeClickMonitor()

                // Learn ONLY when the click stayed in the target app (a click into
                // another app / the desktop is not the target — don't cache junk).
                if TargetAppTracker.shared.targetName == appBefore, stepIndex < self.steps.count {
                    let step = self.steps[stepIndex]
                    let appName = TargetAppTracker.shared.targetName
                    let element = AXTreeReader.shared.elementAt(axPoint: axPoint)
                    // HARVEST GUARD: cache the clicked control's label ONLY if it's
                    // a real, control-like label; else fall back to the planner's
                    // accessibleName (already clean). Either lets a future run
                    // resolve via deep AX. Never cache a text-blob the user hit.
                    let learned = Self.harvestableLabel(from: element) ?? step.accessibleName
                    DebugLogger.log("DESCRIBE", "user clicked the target at (\(Int(axPoint.x)),\(Int(axPoint.y))) — learning '\(learned.isEmpty ? "(pixels only)" : learned)' for next time")
                    if !learned.isEmpty, !step.labelCacheKey.isEmpty {
                        GuideClient.shared.storeLabel(appName: appName,
                                                         stepDescription: step.labelCacheKey,
                                                         axLabel: learned)
                    }
                    // Textless icon → remember its PIXELS + LOCATION.
                    if step.targetType == .icon || step.targetLabel.isEmpty {
                        self.learnIconPixels(at: axPoint, step: step, element: element)
                    }
                    self.harvestGround(step: step, box: nil, point: axPoint, source: "user")
                }

                DebugLogger.log("ENGINE", "describe: click sensed → advancing step \(stepIndex + 1) after \(bufferSeconds)s buffer")
                self.stepEnd = "you found it and clicked it yourself"
                self.snapshotWindows()
                OverlayWindowController.shared.hideDot()
                try? await Task.sleep(nanoseconds: UInt64(bufferSeconds * 1_000_000_000))
                guard self.isRunning, self.currentStepIndex == stepIndex else { return }
                await self.executeStep(index: stepIndex + 1)
            }
        }
    }

    /// True when the click landed on one of Zap's own interactive windows
    /// (the notch panel). The event tap sees ALL clicks — including ours —
    /// unlike an NSEvent global monitor, which excludes our app.
    private func clickIsOnZapUI(_ axPoint: CGPoint) -> Bool {
        let cocoa = ScreenCoordinates.axToCocoa(axPoint)
        return NSApp.windows.contains {
            $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(cocoa)
        }
    }

    /// In describe mode, ⌃⌥⌘N means "I found it, move on" (as well as its
    /// normal re-detect role). Registered transiently for the current step.
    func installManualAdvanceHotkey(forStep stepIndex: Int) {
        // A refind re-enters here; an orphaned observer would swallow ⌃⌥⌘N forever.
        KeyEventTap.shared.removeKeyObserver(keyObserverId)
        keyObserverId = KeyEventTap.shared.addKeyObserver(keyCode: 45, flags: KeyEventTap.cmdOptCtrl) { [weak self] in
            Task { @MainActor in
                guard let self = self, self.isRunning, self.state == .showing,
                      self.currentStepIndex == stepIndex else { return }
                DebugLogger.log("DESCRIBE", "user pressed ⌃⌥⌘N — advancing from described step \(stepIndex + 1)")
                self.stepEnd = "you found it and pressed ⌃⌥⌘N"
                self.removeClickMonitor()
                self.removeKeyAdvanceMonitor()
                let next = stepIndex + 1
                await ScreenCapturer.shared.settleAfterAction()
                guard self.isRunning, self.currentStepIndex == stepIndex else { return }
                await self.executeStep(index: next)
            }
        }
    }

    /// Click monitor accepting a click near ANY of the candidate targets. The
    /// clicked candidate is remembered (relative to the window) so the same
    /// ambiguous step auto-resolves next time — "ask once, never ask again".
    func installMultiClickMonitor(targets: [CGPoint], forStep stepIndex: Int, stepKey: String) {
        removeClickMonitor()
        clickObserverId = KeyEventTap.shared.addClickObserver { [weak self] axPoint, _ in
            Task { @MainActor in
                guard let self = self, self.isRunning, self.state == .showing,
                      self.currentStepIndex == stepIndex,
                      !self.clickIsOnZapUI(axPoint) else { return }
                guard let hit = targets.first(where: {
                    hypot($0.x - axPoint.x, $0.y - axPoint.y) <= self.clickToleranceAX
                }) else {
                    DebugLogger.log("CLICK", "ambiguity: click missed all \(targets.count) candidates")
                    self.noteMiss(stepIndex: stepIndex)
                    return
                }
                self.currentTargetAX = hit
                if let win = AXTreeReader.shared.targetFocusedWindowFrame() {
                    PickMemory.shared.remember(app: TargetAppTracker.shared.targetName,
                                               stepKey: stepKey, axPoint: hit, window: win)
                }
                DebugLogger.log("ENGINE", "ambiguity resolved by user click at (\(Int(hit.x)),\(Int(hit.y))) → advancing (remembered)")
                self.stepEnd = "you clicked one of the matches"
                self.advanceAfterClick(stepIndex: stepIndex)
            }
        }
    }

    /// Installs a global click monitor. For a normal click step, a left-click
    /// on/near the dot advances. For a right-click ("Control-click") step, a
    /// right-click (or control-click) ANYWHERE advances — the user shouldn't have
    /// to also left-click the dot.
    /// `strict`: the target is an AX element with exact bounds, so only a click on it counts.
    func installClickMonitor(target: CGPoint, targetRect: CGRect? = nil, forStep stepIndex: Int,
                                     secondary: Bool, strict: Bool = false) {
        removeClickMonitor()
        clickObserverId = KeyEventTap.shared.addClickObserver { [weak self] axPoint, isRight in
            Task { @MainActor in
                self?.handleGlobalClick(atAX: axPoint, target: target, targetRect: targetRect,
                                        stepIndex: stepIndex, secondary: secondary, isRight: isRight, strict: strict)
            }
        }
    }

    private func handleGlobalClick(atAX clickAX: CGPoint, target: CGPoint, targetRect: CGRect?,
                                   stepIndex: Int, secondary: Bool, isRight: Bool, strict: Bool = false) {
        guard isRunning, state == .showing, currentStepIndex == stepIndex else { return }
        guard !clickIsOnZapUI(clickAX) else { return }

        let dx = clickAX.x - target.x
        let dy = clickAX.y - target.y
        let dist = (dx * dx + dy * dy).squareRoot()
        // Always log while showing — makes "clicked but nothing happened"
        // diagnosable from the debug log (distance vs tolerance).
        DebugLogger.log("CLICK", String(format: "%@ at (%.0f,%.0f) target=(%.0f,%.0f) dist=%.0f tol=%.0f",
            isRight ? "right" : "left", clickAX.x, clickAX.y, target.x, target.y, dist, clickToleranceAX))

        // A click anywhere inside the highlighted REGION (when known) counts —
        // that's the point of the region box — else within the classic radius
        // of the dot. This is the PRIMARY path for every step, left-click
        // included: the previous code required a right-click for "secondary"
        // steps and so a normal left-click on the dot never advanced them.
        let insideRect = targetRect.map { $0.insetBy(dx: -12, dy: -12).contains(clickAX) } ?? false
        // An AX element has exact bounds: the 60 pt radius around its centre would also accept the
        // button next to it, so for those only a click on the element (plus 12 pt) counts.
        let exact = strict && targetRect != nil
        let onSpot = exact ? insideRect : (insideRect || dist <= clickToleranceAX)
        // A target the request names ("Sai") is checked by name: only a click on the spot that shows
        // the name is trusted; on the spot without it, or the name elsewhere, the next screen is checked.
        let named = steps.indices.contains(stepIndex) ? steps[stepIndex].namedItem(in: taskName) : nil
        let el = onSpot || named != nil ? AXTreeReader.shared.elementAt(axPoint: clickAX) : nil
        let showsName = named.map { Self.element(el, shows: $0) } ?? false
        if onSpot || showsName {
            // STAGE the clicked element's label for this step — the user's
            // click is ground truth ("clicked the + icon for playlists").
            // Persisted only when the whole guide finishes, so a botched
            // run never poisons the cache. Element-level, so ANY future task
            // whose step means the same thing ("start a jam" → same + icon)
            // resolves via free AX.
            if stepIndex < steps.count {
                let step = steps[stepIndex]
                if !step.labelCacheKey.isEmpty, let label = Self.harvestableLabel(from: el) {
                    stagedStepLabels[step.labelCacheKey] = label
                    DebugLogger.log("CACHE", "staged '\(label)' for step \(stepIndex + 1) (commits on finish)")
                } else if let el = el {
                    DebugLogger.log("CACHE", "click label not harvestable (role=\(el.role), text='\((el.title.isEmpty ? el.description : el.title).prefix(24))') — not caching")
                }
            }
            if exact, onSpot, stepIndex < steps.count {
                harvestGround(step: steps[stepIndex], box: targetRect, point: nil, source: "ax")
            }
            let shown = el.map { $0.title.isEmpty ? $0.description : $0.title } ?? ""
            let name = shown.isEmpty ? (steps.indices.contains(stepIndex) ? steps[stepIndex].targetLabel : "") : shown
            stepEnd = name.isEmpty ? "you clicked it" : "you clicked “\(name.prefix(60))”"
            let trusted = onSpot && showsName
            if let named { DebugLogger.log("VERIFY", "named '\(named)' \(trusted ? "confirmed under the click" : "not confirmed by the click — checking the next screen")") }
            advanceAfterClick(stepIndex: stepIndex, checkName: trusted ? nil : named)
            return
        }

        // Right-click steps ALSO complete on a right-click anywhere (the user
        // opens a context menu away from the dot) — an extra path, not the only one.
        if secondary && isRight {
            DebugLogger.log("ENGINE", "right-click detected → advancing step \(stepIndex + 1)")
            stepEnd = "you right-clicked"
            advanceAfterClick(stepIndex: stepIndex)
            return
        }

        // OFF-TARGET click: maybe the USER knows better than the dot. Remember it
        // so ⌃⌥⌘N ("that was the right spot, continue") can confirm+learn it even
        // when the click caused no visible screen change. AND, if the screen DOES
        // visibly change right after, auto-learn it and move on.
        // A named item is never swapped for whatever else got clicked ("Bob" is not "Sai").
        if !isRight {
            lastOffTargetClick = (point: clickAX, at: Date(), stepIndex: stepIndex)
            if named == nil { watchOffTargetClick(at: clickAX, stepIndex: stepIndex) }
            noteMiss(stepIndex: stepIndex)
        }
    }

    /// Whether the element under a click shows the named item's text.
    private static func element(_ el: AXElementInfo?, shows name: String) -> Bool {
        guard let el else { return false }
        return "\(el.title) \(el.description) \(el.value)".localizedCaseInsensitiveContains(name)
    }

    func removeClickMonitor() {
        if let id = clickObserverId {
            KeyEventTap.shared.removeClickObserver(id)
            clickObserverId = nil
        }
    }

    // MARK: - Key-to-advance (for type / key steps)

    /// Registers an observe-only matcher (via the CGEventTap) so the step advances
    /// the moment the user presses the exact key combo — works even for system
    /// shortcuts like ⌘Space that an NSEvent global monitor never receives.
    func installKeyComboAdvance(forStep stepIndex: Int, combo: (keyCode: CGKeyCode, flags: CGEventFlags)) {
        removeKeyAdvanceMonitor()
        DebugLogger.log("ENGINE", "key-combo advance armed: \(comboDisplayName(combo)) for step \(stepIndex + 1)")
        keyObserverId = KeyEventTap.shared.addKeyObserver(keyCode: combo.keyCode, flags: combo.flags) { [weak self] in
            Task { @MainActor in
                guard let self = self, self.isRunning, self.state == .showing,
                      self.currentStepIndex == stepIndex else { return }
                DebugLogger.log("ENGINE", "key combo pressed → advancing step \(stepIndex + 1)")
                self.stepEnd = "you pressed \(self.comboDisplayName(combo))"
                self.advanceAfterKey(stepIndex: stepIndex)
            }
        }
    }

    /// Parses a `.key` step into the keycode + modifier flags to listen for.
    /// Reads modifiers from the instruction text and the main key from `step.key`
    /// (or the text). Returns nil if no key could be determined.
    static func keyComboForStep(_ step: Step) -> (keyCode: CGKeyCode, flags: CGEventFlags)? {
        let text = "\(step.instruction) \(step.elementDescription) \(step.targetLabel)".lowercased()
        let flags = modifierFlags(in: text)

        // Main key: prefer the explicit `key` field, then a modifier+letter
        // combo (e.g. "Command + S"), then named keys in the text. The combo
        // letter must be checked before named-key words: "Press ⌘T to open a
        // new tab" is ⌘T, not ⌘Tab. Delete/backspace before space, because
        // "backspace" contains "space".
        if let code = Self.namedKeyCode(step.key ?? "") { return (code, flags) }
        if !flags.isEmpty, let letter = Self.letterAfterModifier(in: text),
           let code = Self.letterKeyCode(letter) {
            return (code, flags)
        }
        if text.contains("backspace") || text.contains("delete") { return (51, flags) }
        if text.contains("spotlight") || text.contains("space") { return (49, flags) }
        if text.contains("return") || text.contains("enter") { return (36, flags) }
        if text.contains("escape") || text.range(of: #"\besc\b"#, options: .regularExpression) != nil { return (53, flags) }
        if text.contains("tab") { return (48, flags) }
        // Number after a modifier — e.g. screenshot shortcuts ⌘⇧3 / ⌘⇧4 / ⌘⇧5.
        if !flags.isEmpty, let code = Self.numberKeyCode(in: text) { return (code, flags) }
        if let letter = Self.letterAfterModifier(in: text), let code = Self.letterKeyCode(letter) {
            return (code, flags)
        }
        return nil
    }

    /// Modifiers named in lowercased step text. Words match whole ("Options",
    /// "shifted", "alternatively" are not modifiers) and "Control Centre" is the
    /// app, not the key; KeyEventTap needs the exact modifiers, so a false one
    /// leaves the step waiting for a combo the user was never told to press.
    static func modifierFlags(in text: String) -> CGEventFlags {
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        var flags: CGEventFlags = []
        if has(#"\b(command|cmd)\b|⌘"#) { flags.insert(.maskCommand) }
        if has(#"\b(option|opt|alt)\b|⌥"#) { flags.insert(.maskAlternate) }
        if has(#"\b(control|ctrl)\b(?!\s+cent(re|er)\b)|⌃"#) { flags.insert(.maskControl) }
        if has(#"\bshift\b|⇧"#) { flags.insert(.maskShift) }
        return flags
    }

    /// Maps a named key string to its US-ANSI keycode.
    private static func namedKeyCode(_ raw: String) -> CGKeyCode? {
        switch raw.lowercased() {
        case "space", "spacebar", "spotlight": return 49
        case "return", "enter": return 36
        case "tab": return 48
        case "escape", "esc": return 53
        case "delete", "backspace": return 51
        default:
            if raw.count == 1, let c = raw.first { return letterKeyCode(c) }
            return nil
        }
    }

    /// Finds the single letter that follows a modifier word (e.g. "command + s",
    /// "command shift t"). Skips chained modifier words, and only accepts the
    /// token IMMEDIATELY after them — scanning further would latch onto stray
    /// articles ("…to open a file" must not become ⌘A). The old version took
    /// the first letter of the next word, so "Command+Option+N" parsed as ⌘O.
    static func letterAfterModifier(in text: String) -> Character? {
        let modList = ["command", "cmd", "⌘", "control", "ctrl", "⌃",
                       "option", "opt", "⌥", "shift", "⇧", "alt"]
        let mods = Set(modList)
        outer: for mod in modList {
            guard let r = text.range(of: mod) else { continue }
            let tail = String(text[r.upperBound...])
            let tokens = tail.components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            for token in tokens {
                if mods.contains(token) { continue }        // chained modifier
                if token.count == 1, let c = token.first, c.isLetter { return c }
                continue outer  // next word isn't a combo letter — try another modifier
            }
        }
        return nil
    }

    /// Finds a digit (0–9) mentioned in a shortcut and returns its US-ANSI
    /// keycode — for screenshot combos like ⌘⇧3, ⌘⇧4, ⌘⇧5.
    private static func numberKeyCode(in text: String) -> CGKeyCode? {
        // US-ANSI keycodes: 1..9,0 → 18,19,20,21,23,22,26,28,25,29.
        let map: [Character: CGKeyCode] = [
            "1": 18, "2": 19, "3": 20, "4": 21, "5": 23,
            "6": 22, "7": 26, "8": 28, "9": 25, "0": 29
        ]
        // Prefer a digit that follows a modifier word/symbol ("shift 4", "⌘⇧3").
        if let letter = letterAfterModifier(in: text), let c = map[letter] { return c }
        for ch in text where map[ch] != nil { return map[ch] }
        return nil
    }

    /// US-ANSI keycodes for letter keys.
    private static func letterKeyCode(_ ch: Character) -> CGKeyCode? {
        let map: [Character: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8,
            "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
            "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40,
            "n": 45, "m": 46
        ]
        return map[Character(ch.lowercased())]
    }

    /// Human-readable name for a combo, e.g. "⌘Space" or "⌃⌥Return".
    func comboDisplayName(_ combo: (keyCode: CGKeyCode, flags: CGEventFlags)) -> String {
        var s = ""
        if combo.flags.contains(.maskControl) { s += "⌃" }
        if combo.flags.contains(.maskAlternate) { s += "⌥" }
        if combo.flags.contains(.maskShift) { s += "⇧" }
        if combo.flags.contains(.maskCommand) { s += "⌘" }
        let key: String
        switch combo.keyCode {
        case 49: key = "Space"
        case 36: key = "Return"
        case 48: key = "Tab"
        case 53: key = "Esc"
        case 51: key = "Delete"
        default:
            let names = Self.letterNames
            key = names[combo.keyCode] ?? "key"
        }
        return s + key
    }

    private static let letterNames: [CGKeyCode: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C",
        9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M"
    ]

    func installKeyAdvanceMonitor(forStep stepIndex: Int, step: Step) {
        removeKeyAdvanceMonitor()
        keyAdvanceMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let chars = event.charactersIgnoringModifiers ?? ""
            Task { @MainActor in
                self?.handleKeyAdvance(code: code, chars: chars, stepIndex: stepIndex, step: step)
            }
        }
    }

    private func handleKeyAdvance(code: UInt16, chars: String, stepIndex: Int, step: Step) {
        guard isRunning, state == .showing, currentStepIndex == stepIndex else { return }

        // For a TYPE step, advance as soon as the user starts typing — the first
        // printable character (or Return/Tab) moves on so they can keep typing
        // while the next step appears.
        if step.action == .type {
            let isPrintable = chars.unicodeScalars.contains {
                CharacterSet.alphanumerics.contains($0)
                    || CharacterSet.punctuationCharacters.contains($0)
                    || CharacterSet.symbols.contains($0)
                    || $0 == " "
            }
            let returnOrTab: Set<UInt16> = [36, 76, 48]
            guard isPrintable || returnOrTab.contains(code) else { return }
            DebugLogger.log("ENGINE", "first keystroke on type step → advancing step \(stepIndex + 1)")
            stepEnd = "you typed it"
            advanceAfterKey(stepIndex: stepIndex)
            return
        }

        // For a KEY step, wait for the specific commit key.
        let commit: Set<UInt16>
        switch (step.key ?? "").lowercased() {
        case "tab": commit = [48]
        case "space": commit = [49]
        case "escape", "esc": commit = [53]
        case "delete", "backspace": commit = [51]
        default: commit = [36, 76] // Return and keypad Enter
        }
        guard commit.contains(code) else { return }
        stepEnd = "you pressed \(step.key?.capitalized ?? "Return")"
        advanceAfterKey(stepIndex: stepIndex)
    }

    private func advanceAfterKey(stepIndex: Int) {
        removeKeyAdvanceMonitor()
        // A keypress (Return in a dialog, ⌘N…) can open a window too — snapshot
        // so the next step can detect it, same as the click path.
        snapshotWindows()
        OverlayWindowController.shared.hideDot()
        let next = stepIndex + 1
        Task { @MainActor in
            await ScreenCapturer.shared.settleAfterAction()
            guard self.isRunning, self.currentStepIndex == stepIndex else { return }
            await self.executeStep(index: next)
        }
    }

    func removeKeyAdvanceMonitor() {
        if let monitor = keyAdvanceMonitor {
            NSEvent.removeMonitor(monitor)
            keyAdvanceMonitor = nil
        }
        if let id = keyObserverId {
            KeyEventTap.shared.removeKeyObserver(id)
            keyObserverId = nil
        }
    }
}
