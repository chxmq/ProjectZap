import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

/// High-level state of a running guide.
enum GuidanceState {
    case idle
    case locating   // taking a screenshot / asking the vision model
    case showing    // dot is on screen, waiting for the user to press Next
    case manual     // couldn't locate; user does it themselves then presses Next
    case complete
}

/// The orchestrator. Walks through a plan one step at a time: locates each step's
/// target on screen, highlights it, speaks the instruction, and advances when the
/// user clicks it (or presses the step's key, or Next). It never clicks for the user.
@MainActor
final class GuidanceEngine: ObservableObject {
    static let shared = GuidanceEngine()

    @Published var isRunning = false
    @Published var state: GuidanceState = .idle
    @Published var currentStepIndex = 0
    @Published var stepCount = 0
    @Published var currentInstruction = ""
    @Published var statusMessage = ""

    private var steps: [Step] = []
    private var taskName = ""
    private var planAppName = ""   // the plan's target app, so a learned plan can auto-open it

    /// CGEventTap click observer (observe-only). NSEvent global monitors miss
    /// clicks consumed by menu/Dock tracking loops; the tap sees them all.
    private var clickObserverId: UUID?
    private var keyAdvanceMonitor: Any?
    /// Transient KeyEventTap observer for a "press this combo" step (e.g. ⌘Space).
    private var keyObserverId: UUID?
    /// Current target in AX global coords (for click-to-advance).
    private var currentTargetAX: CGPoint?
    /// The screenshot used to locate the CURRENT step, kept so that when the
    /// user clicks the real icon (correcting us) we can crop its pixels from the
    /// BEFORE image — the icon is often gone from the after-screen (a deleted
    /// email's trash icon) — and remember them (IconMemory) for free next time.
    private var lastStepCapture: ScreenCapturer.Capture?
    /// How close (in points) a click must be to the dot to count as a hit.
    private let clickToleranceAX: CGFloat = 60
    /// Bumped every time we (re)enter a step so a stale async locate can bail out.
    private var locateToken = 0
    /// Target-app windows at the moment the user completed the last click.
    /// Diffed on the next step: a window that appeared (Trash window, dialog,
    /// preferences panel) is where the next target almost certainly lives.
    private var windowSnapshot: [AXUIElement] = []
    /// Frame of the newly-appeared window, used to narrow AX + OCR search.
    private var preferredWindowFrame: CGRect?
    /// Screen fingerprint at the moment of the last completed action, and
    /// whether the screen visibly changed after it. When an action had NO
    /// visible effect and the next step then can't be found, recovery is told
    /// so — it stops assuming the click worked.
    private var signatureBeforeAction: String?
    private var lastActionChangedScreen = true

    /// The task being guided, for the notch panel.
    var currentTask: String { taskName }
    /// The instruction after the current one, if any.
    var nextInstruction: String? {
        let i = currentStepIndex + 1
        return steps.indices.contains(i) ? steps[i].instruction : nil
    }

    /// How much help this run gives (backs off as the task is learned).
    @Published private(set) var fade: GuideFade = .full
    /// A try-first run had to point at something.
    private var helpShown = false
    /// A try-first step's target, held back until the learner waits or asks.
    @Published private(set) var pendingReveal: CoordinateResolver.Resolution?
    var awaitingReveal: Bool { pendingReveal != nil }

    /// The plan's own title for the Done card, when it gave one.
    private(set) var planTitle: String?
    /// Where the target is, in words, once the learner has clicked off it twice; shown in the panel.
    @Published private(set) var helpLine: String?
    private var misses = MissCounter()

    // Per-run and per-step counts, for the events log and the recovery cap.
    private var runStarted = Date()
    private var runRecoveries = 0
    /// The step the per-step counts belong to; a re-locate of the same step keeps them.
    private var countedStep = -1
    private var stepRecoveries = 0
    private var stepWrongClicks = 0
    /// How the shown step was found (an AX/OCR/vision layer, "describe", "key"…); "" until shown.
    private var stepLayer = ""
    /// A covered target already asked recovery once on this step.
    private var coverHandled = false
    /// Keeps a shown box on its target (see startBoxWatch).
    private var boxWatch: Timer?
    private var scrollMonitor: Any?
    private var lastScrollAt = Date.distantPast
    /// The target window as it looked when the box went up (16x16 grey), and how many times a
    /// change in it re-found this step's target.
    private var watchPixels: [UInt8]?
    private var pixelRefinds = 0
    /// When this step's first box went up; screenshot checks stop GuideConfig.screenCheckWindow after it.
    private var stepBoxSince: Date?
    /// How the shown step ended, in words, for History ("you clicked “File”").
    private var stepEnd = ""
    /// This run step by step, and how it ended, for History.
    private var runLog: [String] = []
    private var runOutcome = ""

    private init() {}

    // MARK: - Lifecycle

    func startGuidance(plan: GuidePlan) {
        NSLog("[Zap] startGuidance: %d steps", plan.steps.count)
        DebugLogger.log("ENGINE", "startGuidance steps=\(plan.steps.count) task=\(plan.task.count) chars")

        // Full reset so a second guide starts clean. onTaskComplete() leaves the
        // engine partially dirty (state=.complete, indices/monitors not cleared);
        // without this reset re-entry would stall.
        resetForNewRun()
        // Keep the id GuideModule set before planning, so the plan call is costed with this run.
        if DebugLogger.runID.isEmpty { DebugLogger.runID = String(UUID().uuidString.prefix(8)) }
        runStarted = Date()
        runRecoveries = 0
        runLog = []
        runOutcome = ""
        ModelClient.callBudget = GuideConfig.maxModelCallsPerTask

        steps = plan.steps
        stepCount = plan.steps.count
        taskName = plan.task
        planTitle = plan.title
        NotificationCenter.default.post(name: .zapGuideStarted, object: nil, userInfo: [
            "task": plan.task, "app": plan.app, "steps": plan.steps.map(\.instruction),
            "log": [String](), "outcome": "Started, not finished.",
        ])
        fade = LearnerProgress.fade(afterCompletions: LearnerProgress.completions(of: plan.task))
        helpShown = false
        if fade == .tryFirst {
            Speaker.shared.speak("You've done this before. Try it yourself first; I'll point if you need me.")
        }
        planAppName = plan.app
        currentStepIndex = 0
        isRunning = true

        // GUARANTEE the plan's app is frontmost before step 1. The planner
        // sometimes omits the "open the app" step (it assumed WhatsApp was up
        // while the user sat in another app) — detection then runs against the
        // WRONG app's screen and points at whatever matched there. Deterministic
        // client-side guard: resolve the app, open/focus it, settle, then start.
        let planApp = plan.app.trimmingCharacters(in: .whitespaces)
        // Zap OPENS the target app itself (native apps are a solved problem),
        // so skip any leading "open the app" steps the planner emitted — the
        // Spotlight dance (⌘Space → type its name → Return) or a Dock click.
        // Without this, "take a photo in Photo Booth" opened Photo Booth AND
        // then instructed the user to open it via Spotlight.
        let startIdx = firstInAppStepIndex(appName: planApp)
        if startIdx > 0 { DebugLogger.log("ENGINE", "skipping \(startIdx) leading 'open \(planApp)' step(s) — Zap opens the app itself") }

        // Open the app when it's NOT frontmost, OR when it IS frontmost but has
        // NO window — a document app (Pages/Preview/…) left running with its window
        // closed needs a fresh window (the template chooser) before "New Document"
        // etc. exist. Without the no-window check, the guide went straight to step 1
        // and failed because there was nothing on screen to point at.
        let appIsFrontmost = TargetAppTracker.shared.targetName.caseInsensitiveCompare(planApp) == .orderedSame
        let appHasWindow = AXTreeReader.shared.targetFocusedWindowFrame() != nil
        if !planApp.isEmpty, (!appIsFrontmost || !appHasWindow),
           let url = AppLauncher.resolveApp(named: planApp) {
            let why = !appIsFrontmost ? "not frontmost (\(TargetAppTracker.shared.targetName))" : "frontmost but has no window"
            DebugLogger.log("ENGINE", "plan app '\(planApp)' \(why) — opening it first")
            NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
            Task {
                await ScreenCapturer.shared.settleAfterAction()
                guard self.isRunning else { return }
                await self.executeStep(index: startIdx)
            }
            return
        }

        Task { await executeStep(index: startIdx) }
    }

    /// The index of the first step that ACTS INSIDE the app, skipping any
    /// leading steps that merely OPEN the target app — Zap opens it itself.
    /// Recognises the Spotlight open-dance (⌘Space, typing the app's name, the
    /// Return that launches it) and a Dock/"open <app>" launch. Conservative:
    /// stops at the first real in-app action and never skips the whole plan.
    private func firstInAppStepIndex(appName: String) -> Int {
        let app = appName.lowercased().trimmingCharacters(in: .whitespaces)
        guard !app.isEmpty else { return 0 }
        var i = 0
        var inOpenDance = false
        while i < steps.count - 1 {          // never skip the final step
            let s = steps[i]
            let text = "\(s.instruction) \(s.elementDescription) \(s.targetLabel)".lowercased()
            let key = (s.key ?? "").lowercased()
            let isSpotlight = text.contains("spotlight")
                || (s.action == .key && key.contains("space"))
            let opensApp = AppLauncher.target(for: s) != nil
                || (text.contains("open") && text.contains(app))
            // Typing the app's name / pressing Return only count as the open
            // dance when we're ALREADY launching (after Spotlight/Dock), so a
            // legitimate leading type or key step is never mistaken for it.
            let typesAppName = inOpenDance && s.action == .type && text.contains(app)
            let launchReturn = inOpenDance && s.action == .key && key.contains("return")
            if isSpotlight || opensApp {
                inOpenDance = true; i += 1; continue
            }
            if typesAppName || launchReturn { i += 1; continue }
            break
        }
        return i
    }

    /// Tears down all transient state from any prior run (monitors, dot, timers,
    /// target, tokens) and returns the engine to idle. Shared by stop + start.
    private func resetForNewRun() {
        locateToken += 1
        stopBoxWatch()
        countedStep = -1
        stepLayer = ""
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        stagedStepLabels.removeAll()   // stale labels must never leak into a new run's cache
        OverlayWindowController.shared.hideDot()
        Speaker.shared.stop()
        currentTargetAX = nil
        pendingReveal = nil
        lastOffTargetClick = nil
        clearHelp()
        windowSnapshot = []
        preferredWindowFrame = nil
        signatureBeforeAction = nil
        lastActionChangedScreen = true
        state = .idle
        statusMessage = ""
        currentInstruction = ""
        currentStepIndex = 0
    }

    // MARK: - New-window tracking

    /// Remember the app's windows right when a click lands (before whatever it
    /// opens has appeared), plus the screen fingerprint for the verification
    /// signal.
    private func snapshotWindows() {
        windowSnapshot = AXTreeReader.shared.targetWindowList().map(\.element)
        signatureBeforeAction = AXTreeReader.shared.targetScreenSignature()
    }

    /// Called at the start of the next step: any window not in the snapshot
    /// just opened — focus detection inside it.
    private func updatePreferredWindow() {
        preferredWindowFrame = nil
        guard !windowSnapshot.isEmpty else { return }
        let current = AXTreeReader.shared.targetWindowList()
        let fresh = current.filter { c in !windowSnapshot.contains { CFEqual($0, c.element) } }
        if let new = fresh.first {
            preferredWindowFrame = new.frame
            DebugLogger.log("WINDOW", "new window appeared (\(new.subrole.isEmpty ? "?" : new.subrole) \(Int(new.frame.width))x\(Int(new.frame.height))) — focusing detection inside it")
        }
    }

    func stopGuidance() {
        if isRunning {
            endRun("stopped")
            if !taskName.isEmpty, !steps.isEmpty {
                NotificationCenter.default.post(name: .zapGuideStopped, object: nil, userInfo: historyInfo)
            }
        }
        stopBoxWatch()
        isRunning = false
        state = .idle
        locateToken += 1
        OverlayWindowController.shared.hideDot()
        Speaker.shared.stop()
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        currentTargetAX = nil
        pendingReveal = nil
        clearHelp()
        statusMessage = ""
        currentInstruction = ""
        currentStepIndex = 0
        stepCount = 0
    }

    // MARK: - Navigation (Next / Back / Re-locate)

    /// Advance to the next step. Ignored while a locate is in flight.
    func nextStep() {
        guard isRunning, state != .locating else { return }
        stepEnd = "skipped with Next"
        let target = currentStepIndex + 1
        OverlayWindowController.shared.hideDot()
        Task { await executeStep(index: target) }
    }

    /// Go back one step.
    func previousStep() {
        guard isRunning, state != .locating, currentStepIndex > 0 else { return }
        let target = currentStepIndex - 1
        OverlayWindowController.shared.hideDot()
        Task { await executeStep(index: target) }
    }

    /// Re-run the current step (take a fresh screenshot and re-locate).
    func relocate() {
        guard isRunning, state != .locating else { return }
        let target = currentStepIndex
        OverlayWindowController.shared.hideDot()
        Task { await executeStep(index: target) }
    }

    /// "Show me again" from the help line: point now if a try-first run is holding back, else re-locate.
    func showAgain() {
        if awaitingReveal { clearHelp(); revealNow() } else { relocate() }
    }

    private func clearHelp() {
        misses.reset()
        helpLine = nil
    }

    // MARK: - Step execution

    private func executeStep(index: Int) async {
        guard isRunning else { return }
        guard index >= 0 else { return }
        // A re-plan re-runs the same index, so an old off-dot click must not confirm the new step.
        lastOffTargetClick = nil
        noteStepOutcome(advancingTo: index)
        stopBoxWatch()
        guard index < steps.count else {
            await onTaskComplete()
            return
        }

        let step = steps[index]
        currentStepIndex = index
        currentInstruction = step.instruction
        statusMessage = "Step \(index + 1) of \(steps.count)"
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        currentTargetAX = nil
        pendingReveal = nil
        clearHelp()

        // A step that can't be undone (or moves money, or touches a password) is said and shown with
        // a caution, even on a run that otherwise stays quiet.
        let caution = step.isRisky ? L10n.t("risky_caution") : ""
        if !caution.isEmpty {
            currentInstruction = "⚠️ \(caution) \(step.instruction)"
            DebugLogger.log("GUARD", "risky step \(index + 1): '\(step.instruction)'")
        }
        if step.silent {
            Speaker.shared.stop() // pure-wait step (e.g. countdown): show, don't narrate
        } else if fade == .short {
            Speaker.shared.speak(LearnerProgress.short(step.instruction) + (caution.isEmpty ? "" : " " + caution))
        } else if fade == .full {
            Speaker.shared.speak(caution.isEmpty ? step.instruction : "\(step.instruction) \(caution)")
        } else if !caution.isEmpty {
            Speaker.shared.speak(caution)
        }

        // URL-GATED navigation: don't point at anything. The user was just told
        // how to get there (type it, use a bookmark, whatever); we simply WATCH
        // the browser URL and advance the moment it matches. Robust to how they
        // navigate — no brittle address-bar → type → Return sequence to mis-point.
        if !step.awaitURL.isEmpty {
            stepLayer = "url"
            beginURLWait(step: step, index: index)
            return
        }

        // Defensive: a planner sometimes emits a keyboard shortcut as a "click"
        // step (e.g. targetLabel "Press Command+Space"). Don't run the locator on
        // that forever — reroute it to a key/info step that just shows a banner.
        let effective = keystrokeRerouted(step) ?? step

        // "Open <app>" / "click the Bin in the Dock" is a solved problem: the OS
        // launches it directly. Dock icons carry NO text, so vision is doing its
        // hardest work for something we can just ask macOS to do.
        if effective.action == .click, let launch = AppLauncher.target(for: effective) {
            stepLayer = "launch"
            await runLauncherStep(effective, launch: launch)
            return
        }

        switch effective.action {
        case .click:
            // A user-choice step ("click the photo you just took", "pick a
            // chat") has NO single correct target — only the user knows which
            // item they mean. Running the detector risks pointing at the wrong
            // thing (e.g. the colour layer grabbing the red camera button on
            // the "click your new photo" step). Skip detection entirely:
            // describe it and advance on any click.
            if isUserChoiceStep(effective) {
                stepLayer = "choice"
                presentUserChoiceStep(effective)
            } else {
                await locateAndShow(step: effective)
            }
        case .type, .key, .info:
            stepLayer = effective.action.rawValue
            presentNonClickStep(effective)
        }
    }

    /// URL-GATED navigation step: no dot. Show the instruction, then poll the
    /// browser URL and advance the instant it matches the target domain — however
    /// the user got there (typing, bookmark, history, autocomplete). This is far
    /// more robust than pointing at the address bar and waiting for a Return.
    private func beginURLWait(step: Step, index: Int) {
        locateToken += 1
        let token = locateToken
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        currentTargetAX = nil
        pendingReveal = nil
        state = .showing
        OverlayWindowController.shared.hideDot()
        OverlayWindowController.shared.showBanner(step.instruction)
        let target = Self.normalizeURLMatch(step.awaitURL)
        statusMessage = "Step \(index + 1) of \(steps.count) — I'll continue once you're on \(target)"
        DebugLogger.log("ENGINE", "URL-wait step \(index + 1): watching for URL to reach '\(target)'")
        // ⌃⌥⌘N lets the user skip ahead if they're already there / stuck.
        installManualAdvanceHotkey(forStep: index)
        Task { @MainActor in
            // Poll (local AX read of the address bar — free) until the URL matches.
            let deadline = Date().addingTimeInterval(180)
            while isRunning, currentStepIndex == index, token == locateToken, Date() < deadline {
                if Self.currentURLMatches(target) {
                    stepEnd = "you reached \(target)"
                    DebugLogger.log("ENGINE", "URL reached '\(target)' — advancing to step \(index + 2)")
                    await ScreenCapturer.shared.settleAfterAction()
                    guard isRunning, currentStepIndex == index, token == locateToken else { return }
                    await executeStep(index: index + 1)
                    return
                }
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
    }

    /// Normalize a target URL to a bare host+path for matching ("https://www.
    /// leetcode.com/" → "leetcode.com").
    static func normalizeURLMatch(_ s: String) -> String {
        var t = s.lowercased().trimmingCharacters(in: .whitespaces)
        for p in ["https://", "http://", "www."] where t.hasPrefix(p) { t = String(t.dropFirst(p.count)) }
        while t.hasSuffix("/") { t = String(t.dropLast()) }
        return t
    }

    /// True when the frontmost browser's current URL is on the target domain.
    /// Matches on the HOST (not a raw substring) so a search query that happens to
    /// contain the domain doesn't false-trigger before the user actually gets there.
    static func currentURLMatches(_ target: String) -> Bool {
        guard !target.isEmpty, let urlStr = AXTreeReader.shared.targetWebURL() else { return false }
        return urlMatches(urlStr, target: target)
    }

    /// `target` is already normalised by `normalizeURLMatch`.
    static func urlMatches(_ urlStr: String, target: String) -> Bool {
        let targetHost = target.split(separator: "/").first.map(String.init) ?? target
        if let host = URLComponents(string: urlStr)?.host?.lowercased(), !host.isEmpty {
            let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            return h == targetHost || h.hasSuffix("." + targetHost)
        }
        // No parseable host (e.g. "leetcode.com/problems" with no scheme): substring fallback.
        return urlStr.lowercased().contains(targetHost)
    }

    /// Present a user-choice step WITHOUT running detection: show the
    /// instruction, drop no dot (there is no single right target), and advance
    /// on any click. Keeps the guide from confidently pointing at the wrong item.
    private func presentUserChoiceStep(_ step: Step) {
        locateToken += 1
        removeClickMonitor()
        OverlayWindowController.shared.hideDot()
        currentTargetAX = nil
        pendingReveal = nil
        state = .showing
        statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — click the one you want"
        // A short dwell so the click that COMPLETED the previous step doesn't
        // instantly satisfy this one.
        installAnyClickAdvance(forStep: currentStepIndex, bufferSeconds: 1.2)
    }

    // MARK: - Launcher steps (open an app / the Trash — no vision needed)

    /// Opening an app or the Trash is the "plumbing" of a task, not a skill worth
    /// teaching — and a Dock icon is textless, so pointing a dot at it is exactly
    /// the awkward, error-prone case. So we just open it via NSWorkspace and move
    /// straight to the first real in-app step. Seamless, and never a wrong Dock dot.
    private func runLauncherStep(_ step: Step, launch: AppLauncher.Target) async {
        locateToken += 1
        let token = locateToken
        removeClickMonitor()
        currentTargetAX = nil
        pendingReveal = nil
        OverlayWindowController.shared.hideDot()
        state = .showing

        DebugLogger.log("LAUNCH", "auto-opening '\(launch.displayName)' (no Dock dot)")
        stepEnd = "Zap opened \(launch.displayName)"
        let spoken = AppLauncher.open(launch)
        Speaker.shared.speak(spoken)
        statusMessage = spoken
        snapshotWindows()

        let idx = currentStepIndex
        Task { @MainActor in
            await ScreenCapturer.shared.settleAfterAction()
            guard self.isRunning, self.currentStepIndex == idx, token == self.locateToken else { return }
            await self.executeStep(index: idx + 1)
        }
    }

    /// If a `.click` step is really a keyboard instruction ("Press Command+Space"),
    /// returns a rerouted key/info step; otherwise nil (it's a genuine click).
    private func keystrokeRerouted(_ step: Step) -> Step? {
        guard step.action == .click else { return nil }
        let text = "\(step.instruction) \(step.targetLabel) \(step.elementDescription)".lowercased()
        guard text.contains("press ") || text.contains("hold ") else { return nil }
        let keyWords = ["command", "cmd", "⌘", "control", "ctrl", "⌃", "option", "⌥",
                        "return", "enter", "spacebar", "space", "spotlight", "escape", " esc", "tab"]
        guard keyWords.contains(where: { text.contains($0) }) else { return nil }

        let hasModifier = !Self.modifierFlags(in: text).isEmpty

        let key: String?
        if hasModifier, Self.letterAfterModifier(in: text) != nil {
            // A modifier+letter combo ("Command+T") — leave key nil so
            // keyComboForStep parses the exact combo. Scanning named keys here
            // would misfire on incidental words ("…to open a new tab").
            key = nil
        }
        // "backspace"/"delete" must be checked BEFORE "space" — "backspace"
        // contains "space" and used to parse as the spacebar.
        else if text.contains("backspace") || text.contains("delete") { key = "delete" }
        else if text.contains("space") || text.contains("spotlight") { key = "space" }
        else if text.contains("return") || text.contains("enter") { key = "return" }
        else if text.contains("escape") || text.contains(" esc") { key = "escape" }
        else if text.contains("tab") { key = "tab" }
        else { key = nil } // a modifier+letter combo — keyComboForStep parses it

        // If there's a modifier (⌘/⌥/⌃/⇧) we can still detect the exact combo even
        // without a named key, so route to .key; only fall back to .info when
        // there's nothing detectable to listen for.
        let action: StepAction = (key != nil || hasModifier) ? .key : .info

        DebugLogger.log("ENGINE", "rerouting keystroke step '\(step.instruction)' → \(action == .key ? "key=\(key ?? "combo")" : "info")")
        return Step(
            index: step.index, instruction: step.instruction, findDescription: step.findDescription,
            targetLabel: "", elementDescription: step.elementDescription,
            action: action, key: key, screenRegion: step.screenRegion,
            targetType: .text, controlKind: step.controlKind,
            anchorText: step.anchorText, anchorPosition: step.anchorPosition
        )
    }

    /// Non-click steps (type text / press a key / informational). Shows a banner
    /// and advances when the user commits (Return, or the specified key).
    private func presentNonClickStep(_ step: Step) {
        locateToken += 1
        state = .showing
        OverlayWindowController.shared.showBanner(step.instruction)

        switch step.action {
        case .info:
            if step.advanceOnAnyClick {
                statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — click it and I'll continue"
                installAnyClickAdvance(forStep: currentStepIndex, bufferSeconds: 3.0)
            } else if step.autoAdvanceSeconds > 0 {
                statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — continuing automatically…"
                scheduleAutoAdvance(after: step.autoAdvanceSeconds, forStep: currentStepIndex)
            } else {
                statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — press Next when ready"
            }
        case .key:
            // A "press this key/combo" step. Detect the EXACT combo (incl. system
            // shortcuts like ⌘Space) and advance the instant the user presses it.
            if let combo = Self.keyComboForStep(step) {
                statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — press \(comboDisplayName(combo)) (or Next)"
                installKeyComboAdvance(forStep: currentStepIndex, combo: combo)
            } else {
                statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — do it, then press \(keyName(for: step))"
                installKeyAdvanceMonitor(forStep: currentStepIndex, step: step)
            }
        default:
            statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — do it, then press \(keyName(for: step))"
            installKeyAdvanceMonitor(forStep: currentStepIndex, step: step)
        }
    }

    /// Advances on ANY left-click (used for steps the guide can't point to
    /// but the user can click themselves, e.g. a search result). After the click it
    /// waits `bufferSeconds` so the next screen can load before the next prompt.
    private func installAnyClickAdvance(forStep stepIndex: Int, bufferSeconds: Double) {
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
    private func installDescribeClickAdvance(forStep stepIndex: Int, bufferSeconds: Double) {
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

    /// Auto-advances the current info step after `seconds`, unless the user has
    /// moved on or corrected in the meantime (guarded by the locate token).
    private func scheduleAutoAdvance(after seconds: Double, forStep stepIndex: Int) {
        let token = locateToken
        DebugLogger.log("ENGINE", "auto-advance armed: \(seconds)s for step \(stepIndex + 1)")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            guard self.isRunning, self.state == .showing,
                  self.currentStepIndex == stepIndex, token == self.locateToken else { return }
            DebugLogger.log("ENGINE", "auto-advance firing → step \(stepIndex + 2)")
            self.stepEnd = "continued on its own"
            OverlayWindowController.shared.hideDot()
            await self.executeStep(index: stepIndex + 1)
        }
    }

    private func keyName(for step: Step) -> String {
        switch (step.key ?? "").lowercased() {
        case "tab": return "Tab"
        case "space": return "Space"
        case "escape", "esc": return "Esc"
        case "delete", "backspace": return "Delete"
        default: return "Enter"
        }
    }

    /// Layered locating: capture screen → CoordinateResolver (AX, OCR, learned
    /// memories, Gemini vision) → highlight or dot, else recovery or a description.
    private func locateAndShow(step: Step) async {
        locateToken += 1
        let token = locateToken
        stopBoxWatch()
        DebugLogger.lastHitLayer = ""
        removeClickMonitor()
        currentTargetAX = nil
        pendingReveal = nil

        state = .locating
        statusMessage = L10n.t("finding")

        guard ScreenRecordingPermission.isGranted else {
            // Screen capture (and thus OCR) needs Screen Recording.
            NSLog("[Zap] locate: Screen Recording NOT granted")
            state = .manual
            statusMessage = "Enable Screen Recording for Zap, then press Next."
            ScreenRecordingPermission.openSettings()
            Speaker.shared.speak("Please enable screen recording for Zap in System Settings, then press Next.")
            return
        }

        // Capture the active display (excludes Zap's own windows).
        guard let firstCapture = await ScreenCapturer.shared.captureActiveScreen() else {
            NSLog("[Zap] locate: captureActiveScreen returned nil")
            guard token == locateToken, isRunning else { return }
            state = .manual
            statusMessage = "I couldn't read the screen. Do it yourself, then press Next."
            return
        }
        var capture = firstCapture
        lastStepCapture = capture   // BEFORE image, for learning icon pixels from a correcting click
        NSLog("[Zap] locate: captured screen %dx%d, resolving step %d", capture.image.width, capture.image.height, currentStepIndex + 1)
        guard token == locateToken, isRunning else { return }

        // Did the last click open a new window? If so, search inside it first.
        updatePreferredWindow()

        // Verification signal: did the last action visibly change anything?
        // (Coarse by design — a toggle changes nothing and that's fine; this
        // only matters when the next step ALSO can't be found.)
        if let before = signatureBeforeAction {
            let now = AXTreeReader.shared.targetScreenSignature()
            lastActionChangedScreen = now != before
            DebugLogger.log("VERIFY", "screen \(lastActionChangedScreen ? "CHANGED" : "unchanged") since last action")
            signatureBeforeAction = nil
        } else {
            lastActionChangedScreen = true
        }

        var resolution = await CoordinateResolver.shared.resolve(
            capture: capture,
            targetLabel: step.targetLabel,
            elementDescription: step.elementDescription,
            stepInstruction: step.instruction,
            findDescription: step.findDescription,
            screenRegion: step.screenRegion,
            task: taskName,
            stepIndex: step.index,
            totalSteps: steps.count,
            cacheKey: step.labelCacheKey,
            targetType: step.targetType,
            controlKind: step.controlKind,
            anchorText: step.anchorText,
            anchorPosition: step.anchorPosition,
            accessibleName: step.accessibleName,
            preferRect: preferredWindowFrame
        )
        guard token == locateToken, isRunning else { return }

        // Retry ONCE after 400ms — the app may be mid-animation (a menu opening,
        // a window appearing) so the AX tree / screenshot are momentarily stale.
        // The retry is LOCAL-ONLY (AX + OCR): if the target became visible after
        // the animation, those fast layers catch it in ~0.5s. Re-running the
        // slow vision layer a second time on a now-stable screen almost never
        // succeeds and would DOUBLE the wait before the describe/recover
        // fallback. So a genuine vision miss goes straight to recovery.
        if resolution == nil {
            DebugLogger.log("ENGINE", "RETRY (local-only) after 400ms (step \(currentStepIndex + 1)) — layers missed")
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard token == locateToken, isRunning else { return }
            if let fresh = await ScreenCapturer.shared.captureActiveScreen() {
                guard token == locateToken, isRunning else { return }
                capture = fresh
                lastStepCapture = capture
                resolution = await CoordinateResolver.shared.resolve(
                    capture: capture,
                    targetLabel: step.targetLabel,
                    elementDescription: step.elementDescription,
                    stepInstruction: step.instruction,
                    findDescription: step.findDescription,
                    screenRegion: step.screenRegion,
                    task: taskName,
                    stepIndex: step.index,
                    totalSteps: steps.count,
                    cacheKey: step.labelCacheKey,
                    localOnly: true,
                    targetType: step.targetType,
                    controlKind: step.controlKind,
                    anchorText: step.anchorText,
                    anchorPosition: step.anchorPosition,
                    accessibleName: step.accessibleName,
                    preferRect: preferredWindowFrame
                )
                guard token == locateToken, isRunning else { return }
            }
        }

        if let resolution = resolution {
            // APPROXIMATE (region) result: we couldn't pin the exact icon but we
            // know the toolbar/panel it's in. Highlight that whole area and speak
            // the locator hint — coarsely-right + descriptive, never a wrong dot.
            if resolution.approximate {
                // If the hint says the element is OFF-SCREEN ("scroll down…") and the
                // app can scroll, run SCROLL ASSIST — a bouncing arrow that polls as
                // the user scrolls and auto-advances the moment the item appears —
                // instead of a static describe box the user has to decode. Fixes the
                // System Settings sidebar item below the fold ("Touch ID & Password").
                let hint = resolution.regionHint.lowercased()
                if hint.contains("scroll"), AXTreeReader.shared.targetHasScrollArea() {
                    let dir = hint.contains("scroll up") || hint.contains("upward") ? "up" : "down"
                    DebugLogger.log("ENGINE", "approximate hint says scroll → scroll assist (\(dir)) for '\(step.targetLabel)'")
                    let found = await beginScrollAssist(step: step, token: token, direction: dir,
                                                        instruction: resolution.regionHint)
                    guard token == locateToken, isRunning else { return }
                    if found { return }
                    // Scroll assist timed out — fall back to the static describe box.
                }
                presentApproximateRegion(resolution, step: step)
                return
            }

            // ALREADY DONE? If this step opens/shows/selects a toggle that is
            // already ON (e.g. Pages' Format panel is already open), clicking
            // it would turn it back OFF. Skip straight to the next step.
            if let el = resolution.axElement, stepIsAlreadySatisfied(step, element: el) {
                DebugLogger.log("ENGINE", "step \(currentStepIndex + 1) already satisfied (toggle on) — skipping without clicking")
                stepEnd = "already done, skipped"
                Speaker.shared.speak("That's already open, moving on.")
                let next = currentStepIndex + 1
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard token == locateToken, isRunning else { return }
                await executeStep(index: next)
                return
            }


            // Several confident, distinct matches — never guess. Show numbered
            // badges on all of them and let the user click the right one (or
            // auto-resolve if the user already picked for this step before).
            if !resolution.alternates.isEmpty {
                await presentAmbiguity(step: step, primary: resolution.axPoint, alternates: resolution.alternates,
                                       capture: capture)
                return
            }

            // A USER-CHOICE step (pick which chat / which file / which contact):
            // don't point at one specific item — let the user choose any and
            // advance on their click. Detected from the description.
            if isUserChoiceStep(step) {
                stepLayer = "choice"
                currentTargetAX = resolution.axPoint
                presentTargetVisual(resolution)
                state = .showing
                statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — click the one you want"
                installAnyClickAdvance(forStep: currentStepIndex, bufferSeconds: 2.0)
                return
            }

            showTarget(resolution, step: step)
            return
        }

        // Before giving up, self-heal. RECOVERY runs FIRST: the most common
        // failure is a planner label that differs from the visible one (step
        // says "Empty Trash", the real button is "Empty") — recovery relabels
        // that in ~2s. The old order sent the user scrolling for ~18s even
        // when the element was already on screen under a different name.
        guard token == locateToken, isRunning else { return }
        // Recovery (attemptRecovery) already triggers scroll assist itself when
        // the recovery model says the element is genuinely off-screen (it
        // returns a scrollDirection). We do NOT scroll-assist as a blind
        // fallback just because a scroll area exists — the element is usually
        // on screen and simply unnamed, and a pointless scroll prompt is worse
        // than an honest description (user feedback: scroll must be necessary,
        // not a catch-all).
        if await attemptRecovery(step: step, capture: capture, token: token) { return }
        guard token == locateToken, isRunning else { return }
        describeTargetInstead(step: step)
    }

    private func describeTargetInstead(step: Step) {
        stepLayer = "describe"
        OverlayWindowController.shared.hideDot()
        // MUST be .showing: the any-click advance monitor only fires in the
        // .showing state, so using .manual here (the old bug) meant the user's
        // clicks were ignored and the guide never advanced.
        state = .showing

        let what = [step.elementDescription, step.findDescription, step.instruction]
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? step.instruction
        let whereText = regionPhrase(step.screenRegion)
        let base = whereText.isEmpty
            ? "I can't point to it exactly. Find \(what) yourself"
            : "I can't point to it exactly. \(whereText), find \(what)"
        let spoken = "\(base). Click it, or press Control Option Command N when you've found it, and I'll continue."

        currentInstruction = spoken
        statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — click it (or ⌃⌥⌘N) and I'll continue"
        OverlayWindowController.shared.showBanner(spoken)
        Speaker.shared.speak(spoken)
        DebugLogger.log("DESCRIBE", "not confident — describing instead of guessing: '\(what)'")
        // Advance when the user clicks the thing themselves — AND learn from that
        // click so next time the guide points at it exactly.
        installDescribeClickAdvance(forStep: currentStepIndex, bufferSeconds: 2.0)
        // …or when they press ⌃⌥⌘N to say "found it, continue".
        installManualAdvanceHotkey(forStep: currentStepIndex)
    }

    /// APPROXIMATE result: we know the toolbar/panel but not the exact icon.
    /// Highlight the whole containing area (a big box we're confident about) and
    /// speak Gemini's locator hint, so the user's eye finds the icon and their
    /// click inside the area advances. Coarsely-right + descriptive beats a
    /// confident wrong dot — the goal is to TEACH, and we can't be wrong.
    private func presentApproximateRegion(_ resolution: CoordinateResolver.Resolution, step: Step) {
        stepLayer = "approximate"
        currentTargetAX = resolution.axPoint
        state = .showing

        let what = [step.elementDescription, step.findDescription, step.instruction]
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? step.instruction
        let locator = resolution.regionHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let spoken = locator.isEmpty
            ? "Look in the highlighted area for \(what), and click it — I'll continue."
            : "\(locator). It's in the highlighted area — click it and I'll continue."

        currentInstruction = spoken
        statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — click it in the highlighted area"

        // Highlight the CONTAINING box directly — bypasses highlightableFrame's
        // small-control size cap, because a toolbar/panel is legitimately large.
        if let frame = resolution.targetFrame {
            OverlayWindowController.shared.showHighlight(axRect: frame, caption: spoken)
        } else {
            OverlayWindowController.shared.showDot(at: resolution.axPoint, caption: spoken)
        }
        Speaker.shared.speak(spoken)
        DebugLogger.log("DESCRIBE", "approximate region — highlighting group + hint: '\(locator.isEmpty ? what : locator)'")

        // A click anywhere INSIDE the highlighted area advances (that's the whole
        // point of the region), or ⌃⌥⌘N to say "found it".
        installClickMonitor(target: resolution.axPoint, targetRect: resolution.targetFrame,
                            forStep: currentStepIndex, secondary: false)
        installManualAdvanceHotkey(forStep: currentStepIndex)
        startBoxWatch(element: nil, frame: nil)
    }

    /// In describe mode, ⌃⌥⌘N means "I found it, move on" (as well as its
    /// normal re-detect role). Registered transiently for the current step.
    private func installManualAdvanceHotkey(forStep stepIndex: Int) {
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

    /// True when the step wants to OPEN/SHOW/SELECT a toggle that is already on
    /// — clicking it again would undo it. Only for activate-intent steps; a
    /// "turn off"/"close"/"uncheck" step legitimately clicks an on toggle.
    private func stepIsAlreadySatisfied(_ step: Step, element: AXUIElement) -> Bool {
        guard AXTreeReader.shared.isToggleOn(element) == true else { return false }
        let t = "\(step.instruction) \(step.elementDescription)".lowercased()
        let deactivate = ["turn off", "close", "hide", "uncheck", "deselect", "disable", "collapse"]
        if deactivate.contains(where: { t.contains($0) }) { return false }
        let activate = ["open", "show", "select", "click", "go to", "switch to", "enable", "turn on", "expand", "reveal"]
        return activate.contains { t.contains($0) }
    }

    /// Human phrasing for where a region is, used by the describe fallback.
    private func regionPhrase(_ region: ScreenRegion) -> String {
        switch region {
        case .menuBar:     return "In the menu bar at the very top"
        case .ribbon:      return "In the toolbar at the top of the window"
        case .sidebar:     return "In the panel on the side of the window"
        case .dialog:      return "In the box that just opened"
        case .statusBar:   return "At the bottom of the window"
        case .spreadsheet: return "In the main area of the window"
        case .fullScreen:  return ""
        }
    }

    // MARK: - Target presentation (dotted region highlight, dot fallback)

    /// Shows the located target and arms click-to-advance. When the resolving
    /// layer knows the element's bounds, a dotted region highlight is drawn
    /// around it (HeyClicky-style — a clickable AREA beats a bare point);
    /// otherwise the classic pulsing dot.
    private func showTarget(_ resolution: CoordinateResolver.Resolution, step: Step) {
        // The AX tree also finds controls hidden under a pop-up, an ad, a cookie banner or another
        // window. Pointing there would have the learner click the thing on top, so ask recovery
        // (once per step) to plan closing it first.
        if let element = resolution.axElement, AXTreeReader.shared.isCovered(element, at: resolution.axPoint) {
            DebugLogger.log("COVER", "step \(currentStepIndex + 1) target is covered at (\(Int(resolution.axPoint.x)),\(Int(resolution.axPoint.y)))")
            if !coverHandled {
                coverHandled = true
                stepLayer = "covered"
                OverlayWindowController.shared.hideDot()
                let label = step.targetLabel.isEmpty ? step.elementDescription : step.targetLabel
                let message = "Something is on top of “\(label)”: a pop-up, ad, cookie banner, dialog or another window. Replan starting with a step to close or dismiss it (its X, Close, Accept, No thanks or Skip), then continue with this step."
                Task { await self.runVoiceCorrection(stepIndex: self.currentStepIndex, message: message) }
                return
            }
            Speaker.shared.speak("Something may be covering it. Close any pop-up or ad over it first.")
        }
        currentTargetAX = resolution.axPoint
        stepLayer = DebugLogger.lastHitLayer.isEmpty ? "located" : DebugLogger.lastHitLayer
        presentTargetVisual(resolution)
        state = .showing
        statusMessage = L10n.step(currentStepIndex + 1, steps.count) + L10n.t("click_highlight")
        installClickMonitor(target: resolution.axPoint, targetRect: highlightableFrame(resolution.targetFrame),
                            forStep: currentStepIndex, secondary: isSecondaryClickStep(step),
                            strict: resolution.axElement != nil)
    }

    /// Draws the highlight box (when bounds are known and sane) or the dot.
    /// On a try-first run it waits, so a learner who remembers the step never sees it;
    /// the click monitor is already armed, so the right click advances meanwhile.
    private func presentTargetVisual(_ resolution: CoordinateResolver.Resolution) {
        guard fade == .tryFirst else { drawTargetVisual(resolution); return }
        let token = locateToken
        let index = currentStepIndex
        pendingReveal = resolution
        DispatchQueue.main.asyncAfter(deadline: .now() + LearnerProgress.tryFirstDelay) { [weak self] in
            guard let self, self.isRunning, token == self.locateToken, index == self.currentStepIndex,
                  self.pendingReveal != nil else { return }
            self.revealNow()
        }
    }

    /// Try first: the learner asked to see the target instead of waiting.
    func revealNow() {
        guard let resolution = pendingReveal else { return }
        pendingReveal = nil
        helpShown = true
        Speaker.shared.speak(LearnerProgress.short(currentInstruction))
        drawTargetVisual(resolution)
    }

    private func drawTargetVisual(_ resolution: CoordinateResolver.Resolution) {
        if let frame = highlightableFrame(resolution.targetFrame) {
            OverlayWindowController.shared.showHighlight(axRect: frame, caption: currentInstruction)
        } else {
            OverlayWindowController.shared.showDot(at: resolution.axPoint, caption: currentInstruction)
        }
        startBoxWatch(element: resolution.axElement, frame: resolution.targetFrame)
    }

    // MARK: - Keeping a shown box on its target

    /// The screen is read once per step, so without this a box stays where the screen was when it
    /// was read. While a box shows: an AX target is followed as it moves (scroll, reflow, resize),
    /// and re-found when it disappears or something covers it; any other target is re-found once
    /// the window moves, a dialog or menu opens, or the page scrolls. A switch to another app is
    /// ignored: the learner is just looking elsewhere.
    private func startBoxWatch(element: AXUIElement?, frame: CGRect?) {
        stopBoxWatch()
        let token = locateToken
        let stepIndex = currentStepIndex
        let pid = TargetAppTracker.shared.targetPID
        let started = Date()
        // Window place and count, an open dialog or menu. Not the window title: a browser or mail
        // title changes by itself (unread counts) and would re-find for nothing.
        func screenState() -> String {
            let ax = AXTreeReader.shared
            return "\(String(describing: ax.targetFocusedWindowFrame()))|\(ax.targetWindowList().count)|\(ax.targetFocusedDialogFrame() != nil)|\(ax.targetHasOpenMenu())"
        }
        let shownState = screenState()
        var previousState = shownState
        var shownFrame = frame
        var ticks = 0
        watchPixels = nil
        // From the step's first box, so a re-find does not restart the window.
        let boxSince = stepBoxSince ?? Date()
        stepBoxSince = boxSince
        if Self.shouldScreenCheck(elapsed: Date().timeIntervalSince(boxSince), refinds: pixelRefinds) {
            Task { await self.screenCheck(token: token, stepIndex: stepIndex) }   // the "as shown" look
        }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            Task { @MainActor in self?.lastScrollAt = Date() }
        }
        boxWatch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isRunning, self.state == .showing, token == self.locateToken,
                      stepIndex == self.currentStepIndex else { self.stopBoxWatch(); return }
                guard TargetAppTracker.shared.targetPID == pid else { return }
                ticks += 1
                if ticks % 5 == 0, Self.shouldScreenCheck(elapsed: Date().timeIntervalSince(boxSince), refinds: self.pixelRefinds) {   // every 2.5 s
                    Task { await self.screenCheck(token: token, stepIndex: stepIndex) }
                }
                if let element {
                    guard let now = AXTreeReader.shared.liveFrame(of: element) else { self.refind("the target is gone"); return }
                    let centre = CGPoint(x: now.midX, y: now.midY)
                    // Once showTarget has handled a cover this step it shows the box anyway; re-finding again would loop.
                    if !self.coverHandled, AXTreeReader.shared.isCovered(element, at: centre) { self.refind("something covers the target"); return }
                    if let old = shownFrame, abs(now.midX - old.midX) + abs(now.midY - old.midY) + abs(now.width - old.width) > 4 {
                        shownFrame = now
                        self.followTarget(to: now, stepIndex: stepIndex)
                    }
                    return
                }
                let scrolled = self.lastScrollAt > started && Date().timeIntervalSince(self.lastScrollAt) > 0.6
                let state = screenState()
                // Changed, and the same for two ticks: the window has stopped moving.
                if scrolled || (state != shownState && state == previousState) {
                    self.refind(scrolled ? "the page scrolled" : "the window or dialog changed")
                }
                previousState = state
            }
        }
    }

    /// Every 2.5 s while a box shows: a fresh screenshot of the target's window (it stays on this
    /// Mac). A real change there that the AX checks can't see (a new page, a pop-up drawn inside
    /// it, content that moved) finds the target again. Video or animation would change it every
    /// time, so at most 3 such re-finds per step; and only in the step's first 2 minutes of
    /// showing, so a box left up for hours does not screenshot all that time.
    private func screenCheck(token: Int, stepIndex: Int) async {
        guard let capture = await ScreenCapturer.shared.captureActiveScreen(scale: 0.25),
              isRunning, state == .showing, token == locateToken, stepIndex == currentStepIndex else { return }
        let screen = ScreenCoordinates.axFrame(of: capture.screen)
        let window = AXTreeReader.shared.targetFocusedWindowFrame().flatMap { Self.normalized($0, in: screen) }
        let image = window.flatMap { capture.image.cropNormalized(x: $0.minX, y: $0.minY, w: $0.width, h: $0.height) } ?? capture.image
        guard let pixels = ScreenCapturer.tinyHash(image) else { return }
        guard let shown = watchPixels else { watchPixels = pixels; return }
        guard !ScreenCapturer.framesMatch(shown, pixels) else { return }
        pixelRefinds += 1
        refind("the screen changed (\(pixelRefinds)/3)")
    }

    /// Whether a shown box still gets screenshot checks: only for the step's first
    /// GuideConfig.screenCheckWindow seconds, and until 3 of them have re-found the target.
    static func shouldScreenCheck(elapsed: TimeInterval, refinds: Int) -> Bool {
        elapsed < GuideConfig.screenCheckWindow && refinds < 3
    }

    /// A window's place on its screen as fractions (0–1), or nil when it is mostly off that screen.
    static func normalized(_ window: CGRect, in screen: CGRect) -> CGRect? {
        let w = window.intersection(screen)
        guard !w.isNull, w.width > 40, w.height > 40, screen.width > 0, screen.height > 0 else { return nil }
        return CGRect(x: (w.minX - screen.minX) / screen.width, y: (w.minY - screen.minY) / screen.height,
                      width: w.width / screen.width, height: w.height / screen.height)
    }

    private func stopBoxWatch() {
        boxWatch?.invalidate()
        boxWatch = nil
        if let monitor = scrollMonitor { NSEvent.removeMonitor(monitor) }
        scrollMonitor = nil
    }

    /// The AX target moved: move the box and the click area with it.
    private func followTarget(to frame: CGRect, stepIndex: Int) {
        guard steps.indices.contains(stepIndex) else { return }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        currentTargetAX = centre
        lastStepCapture = nil   // the screenshot predates the move; harvest/IconMemory would pair it with the new spot
        if let box = highlightableFrame(frame) {
            OverlayWindowController.shared.showHighlight(axRect: box, caption: currentInstruction)
        } else {
            OverlayWindowController.shared.showDot(at: centre, caption: currentInstruction)
        }
        // A "pick any" step keeps its any-click advance; only a pointed-at target moves its click area.
        guard stepLayer != "choice" else { return }
        installClickMonitor(target: centre, targetRect: highlightableFrame(frame), forStep: stepIndex,
                            secondary: isSecondaryClickStep(steps[stepIndex]), strict: true)
    }

    /// The shown box went stale: hide it and find the step's target again on the screen as it is
    /// now, without reading the instruction out again.
    private func refind(_ why: String) {
        stopBoxWatch()
        guard isRunning, steps.indices.contains(currentStepIndex) else { return }
        DebugLogger.log("WATCH", "\(why) — finding step \(currentStepIndex + 1) again")
        OverlayWindowController.shared.hideDot()
        removeClickMonitor()
        let step = keystrokeRerouted(steps[currentStepIndex]) ?? steps[currentStepIndex]
        Task { await self.locateAndShow(step: step) }
    }

    /// A frame is highlightable when it looks like a CONTROL, not a container.
    /// Wide-but-short things (a browser address/search bar, a full-width text
    /// field) are legit controls and SHOULD get the outline — the old 480pt
    /// width cap wrongly demoted them to a bare dot. A panel/window is rejected
    /// by height (tall) or sheer area, not width alone.
    private func highlightableFrame(_ frame: CGRect?) -> CGRect? {
        guard let f = frame, f.width >= 8, f.height >= 8,
              f.width <= 900, f.height <= 160,
              f.width * f.height <= 90_000       // reject big panels (e.g. 700×300)
        else { return nil }
        return f
    }

    // MARK: - Ambiguity ("Empty" in three places — ask, don't guess)

    /// Shows numbered badges over every confident match; the user's click on
    /// any of them completes the step.
    private func presentAmbiguity(step: Step, primary: CGPoint, alternates: [CGPoint],
                                  capture: ScreenCapturer.Capture) async {
        let all = [primary] + alternates
        let token = locateToken
        state = .showing
        stepLayer = "pick"
        // The user can move on while the pick call is out; don't swap the new step's own watcher for this one.
        defer { if token == locateToken { startBoxWatch(element: nil, frame: nil) } }

        // LEARNED PICK: if the user already chose among these look-alikes on a
        // previous run, don't ask again — point at the candidate nearest where
        // they picked last time (position, remembered relative to the window).
        if let win = AXTreeReader.shared.targetFocusedWindowFrame(),
           let remembered = PickMemory.shared.recall(app: TargetAppTracker.shared.targetName,
                                                     stepKey: step.labelCacheKey, window: win),
           let nearest = all.min(by: { hypot($0.x - remembered.x, $0.y - remembered.y)
                                     < hypot($1.x - remembered.x, $1.y - remembered.y) }) {
            DebugLogger.log("ENGINE", "PICK MEMORY hit — auto-pointing at remembered candidate (\(Int(nearest.x)),\(Int(nearest.y))), not asking")
            currentTargetAX = nearest
            OverlayWindowController.shared.showDot(at: nearest, caption: currentInstruction)
            statusMessage = "Step \(currentStepIndex + 1) of \(steps.count)"
            // Still accept any candidate (memory can be slightly off) and re-store
            // whichever they actually click, so the pick self-corrects.
            installMultiClickMonitor(targets: all, forStep: currentStepIndex, stepKey: step.labelCacheKey)
            return
        }

        // Instead of asking the user to pick among 2–3 look-alikes, let Gemini
        // CHOOSE (Set-of-Mark). We stamp numbered badges on the REAL candidate
        // points and ask which is the target — a reliable multiple-choice, and
        // the dot lands on a real element's exact centre. Falls back to badges
        // on any miss.
        if all.count >= 2 {
            // Badges go on the screenshot the candidate points came from, not a newer one.
            if let annotated = CandidateStamp.stamp(points: all, on: capture.image, screen: capture.screen) {
                let target = step.targetLabel.isEmpty ? step.elementDescription : step.targetLabel
                let id = await GuideClient.shared.pickElement(
                    imageBase64: annotated, target: target,
                    stepInstruction: step.instruction, count: all.count)
                guard token == locateToken, isRunning else { return }
                if id >= 1, id <= all.count {
                    let chosen = all[id - 1]
                    DebugLogger.log("ENGINE", "set-of-mark pick: Gemini picked candidate #\(id) at (\(Int(chosen.x)),\(Int(chosen.y))) — precise dot, no badges")
                    currentTargetAX = chosen
                    OverlayWindowController.shared.showDot(at: chosen, caption: currentInstruction)
                    statusMessage = "Step \(currentStepIndex + 1) of \(steps.count)"
                    // Still accept any candidate + remember the pick (self-correcting).
                    installMultiClickMonitor(targets: all, forStep: currentStepIndex, stepKey: step.labelCacheKey)
                    return
                }
                DebugLogger.log("ENGINE", "set-of-mark pick: Gemini returned \(id) (no confident pick) — falling back to badges")
            }
        }

        statusMessage = "Step \(currentStepIndex + 1) of \(steps.count) — I see \(all.count) matches; click the right one"
        OverlayWindowController.shared.showCandidateBadges(at: all, caption: currentInstruction)
        Speaker.shared.speak("I found \(all.count) places that look right. Click the correct one and I'll continue.")
        installMultiClickMonitor(targets: all, forStep: currentStepIndex, stepKey: step.labelCacheKey)
    }

    /// Click monitor accepting a click near ANY of the candidate targets. The
    /// clicked candidate is remembered (relative to the window) so the same
    /// ambiguous step auto-resolves next time — "ask once, never ask again".
    private func installMultiClickMonitor(targets: [CGPoint], forStep stepIndex: Int, stepKey: String) {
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

    /// Self-healing: screenshot → Gemini recovery. The model can correct the
    /// element label (then we retry OCR/AX) or replan all remaining steps.
    /// Returns true if it handled the step (showed a dot or replanned).
    private func attemptRecovery(step: Step, capture: ScreenCapturer.Capture, token: Int, userMessage: String = "") async -> Bool {
        // A step that keeps failing hands over instead of spending a screenshot call each time.
        // What the learner says or types is always heard.
        if userMessage.isEmpty, stepRecoveries >= GuideConfig.maxRecoveriesPerStep {
            DebugLogger.log("GUARD", "recovery cap (\(GuideConfig.maxRecoveriesPerStep)) reached on step \(currentStepIndex + 1) — handing over")
            return false
        }
        stepRecoveries += 1
        runRecoveries += 1
        state = .locating
        statusMessage = userMessage.isEmpty ? "Let me take a closer look..." : "Got it — let me fix that..."
        let spinnerPoint = ScreenCoordinates.cocoaToAX(NSEvent.mouseLocation)
        OverlayWindowController.shared.showLoading(at: spinnerPoint)

        guard let (base64, size) = ScreenCapturer.compressedJPEGBase64(capture.image) else { return false }

        // Verification signal → recovery: when the previous action visibly did
        // nothing AND we now can't find this step's target, the model should
        // not assume the click worked (the wrong thing may have been pressed,
        // or the press was a silent no-op).
        var recoveryMessage = userMessage
        if recoveryMessage.isEmpty && !lastActionChangedScreen && currentStepIndex > 0 {
            recoveryMessage = "Note: the previous step's click appears to have had no visible effect — the screen looks the same as before it."
            DebugLogger.log("VERIFY", "recovery informed: previous action had no visible effect")
        }

        let result: RecoverResult
        do {
            result = try await GuideClient.shared.recover(
                screenshotBase64: base64,
                imageWidth: Int(size.width),
                imageHeight: Int(size.height),
                task: taskName,
                stepIndex: step.index,
                totalSteps: steps.count,
                instruction: step.instruction,
                targetLabel: step.targetLabel,
                userMessage: recoveryMessage
            )
        } catch {
            DebugLogger.log("ENGINE", "recover failed: \(error)")
            return false
        }

        guard token == locateToken, isRunning else { return true }
        OverlayWindowController.shared.hideDot()

        // 1. Replan: replace remaining steps and continue from here.
        if result.replan, !result.steps.isEmpty {
            DebugLogger.log("ENGINE", "replanning \(result.steps.count) steps from index \(currentStepIndex)")
            replacePlan(from: currentStepIndex, with: result.steps)
            await executeStep(index: currentStepIndex)
            return true
        }

        // 2. Scroll assist: the element is off-screen but would appear on scroll.
        if !result.scrollDirection.isEmpty {
            let found = await beginScrollAssist(step: step, token: token,
                                                direction: result.scrollDirection,
                                                instruction: result.updatedInstruction)
            if !found {
                // Timed out: clear the arrow and hand over to the user instead
                // of leaving a stale scroll prompt on screen.
                guard token == locateToken, isRunning else { return true }
                OverlayWindowController.shared.hideDot()
                state = .manual
                statusMessage = L10n.t("manual_fallback")
                Speaker.shared.speak(L10n.t("spoken_not_found"))
            }
            return true
        }

        // 3. Relabel: retry the resolver with the model's corrected label.
        let relabel = result.visibleLabel
        // GARBAGE GUARD: recovery reads OCR context and occasionally echoes a
        // garbled fragment back as visibleLabel. OCR will then happily
        // "confirm" it — the garbage came FROM the screen — repointing the dot
        // at noise. An implausible label is demoted to a description-only hint
        // (vision can still use it semantically); it is never OCR-exact-matched.
        let relabelIsClean = Self.isPlausibleVisibleLabel(relabel)
        if !relabel.isEmpty, !relabelIsClean {
            DebugLogger.log("ENGINE", "recover label '\(relabel)' looks like OCR garbage — demoting to description-only hint")
        }
        if !relabel.isEmpty {
            // The model took seconds; find the relabelled target on the screen as it is now.
            let fresh = await ScreenCapturer.shared.captureActiveScreen() ?? capture
            guard token == locateToken, isRunning else { return true }
            lastStepCapture = fresh
            let retry = await CoordinateResolver.shared.resolve(
                capture: fresh,
                targetLabel: relabelIsClean ? relabel : "",
                elementDescription: relabel,
                stepInstruction: step.instruction,
                findDescription: relabel,
                screenRegion: step.screenRegion,
                task: taskName,
                stepIndex: step.index,
                totalSteps: steps.count,
                targetType: step.targetType,
                controlKind: step.controlKind,
                accessibleName: step.accessibleName
            )
            guard token == locateToken, isRunning else { return true }
            if let retry = retry {
                // Keep the corrected label: a later re-find (scroll, page change) would
                // otherwise look for the old one and pay for vision + recovery again.
                if relabelIsClean, steps.indices.contains(currentStepIndex) {
                    steps[currentStepIndex] = Self.relabelled(steps[currentStepIndex], label: relabel)
                }
                // Cache only a clean model label that the AX tree itself just
                // confirmed (retry resolved to a real element). The cache is an
                // AX-ONLY lookup next run, so an OCR-only label is dead weight
                // there — and one bad voice correction would poison the step.
                if !result.visibleLabel.isEmpty, relabelIsClean, retry.axElement != nil {
                    GuideClient.shared.storeLabel(
                        appName: TargetAppTracker.shared.targetName,
                        stepDescription: step.labelCacheKey,
                        axLabel: result.visibleLabel
                    )
                    DebugLogger.log("RESOLVE", "LABEL_CACHE_STORED (relabel): '\(result.visibleLabel)' for key '\(step.labelCacheKey)'")
                }
                applyUpdatedInstruction(result.updatedInstruction)
                if retry.approximate {
                    presentApproximateRegion(retry, step: step)
                    return true
                }
                if !retry.alternates.isEmpty {
                    await presentAmbiguity(step: step, primary: retry.axPoint, alternates: retry.alternates,
                                           capture: fresh)
                    return true
                }
                showTarget(retry, step: step)
                return true
            }
        }

        return false
    }

    /// Whether a recovery visibleLabel looks like real on-screen label text
    /// rather than a garbled OCR fragment or a whole spoken sentence: short
    /// (2–40 chars, ≤5 words) and mostly letters. Implausible labels are used
    /// as description hints only, never OCR-exact-matched or cached.
    static func isPlausibleVisibleLabel(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2, t.count <= 40 else { return false }
        guard t.split(whereSeparator: { $0.isWhitespace }).count <= 5 else { return false }
        let letters = t.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        return Double(letters) / Double(t.count) >= 0.5
    }

    /// HARVEST GUARD — the gate before a user's click teaches a TEXT LABEL to the
    /// label cache. A click only yields a cacheable label when BOTH:
    ///  1. the text looks like a control label (isPlausibleVisibleLabel: short,
    ///     mostly letters, ≤5 words) — not an email body / stray value, and
    ///  2. the clicked element is a REAL control (button/menu/checkbox/tab/link/
    ///     field), not a static-text blob, row, or generic group.
    /// Without this, a mis-harvested neighbour poisoned the cache: a
    /// paperclip step cached "New Message", a "To" step cached a whole email
    /// preview line. Icons still learn via pixels/location separately — this only
    /// gates the TEXT-label store. Returns the clean label, or nil to skip caching.
    private static let harvestControlRoles: Set<String> =
        ["AXButton", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox",
         "AXRadioButton", "AXTab", "AXLink", "AXToolbarButton", "AXMenuBarItem", "AXTextField"]

    static func harvestableLabel(from element: AXElementInfo?) -> String? {
        guard let el = element else { return nil }
        let label = (el.title.isEmpty ? el.description : el.title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPlausibleVisibleLabel(label) else { return nil }
        guard harvestControlRoles.contains(el.role) else { return nil }
        return label
    }

    /// The element isn't on screen — it's probably off the visible area. Show a
    /// bouncing arrow at the scroll bar and ask the user to scroll, polling
    /// (AX + OCR only — fast, free) until it appears. Returns true if found.
    @discardableResult
    private func beginScrollAssist(step: Step, token: Int, direction: String = "", instruction: String = "") async -> Bool {
        let label = step.targetLabel.isEmpty ? step.instruction : step.targetLabel
        // Scroll-bar anchor: right edge of the target app's window, vertically
        // centered. Falls back to the right edge of the primary screen.
        func scrollAnchor() -> CGPoint {
            if let f = AXTreeReader.shared.targetFocusedWindowFrame() {
                return CGPoint(x: f.maxX - 22, y: f.midY)
            }
            let s = ScreenCoordinates.primaryScreen?.frame ?? .zero
            return CGPoint(x: s.width - 22, y: ScreenCoordinates.primaryHeight / 2)
        }

        // Direction: honor an explicit hint, else start downward (most common).
        var down = direction.lowercased() != "up"
        let baseText = instruction.isEmpty
            ? "I can't see \(label) yet — scroll to find it and I'll point to it."
            : instruction
        DebugLogger.log("ENGINE", "scroll assist: arrow for '\(label)' (start down=\(down))")

        state = .manual
        currentInstruction = baseText

        // Poll up to ~18s. Flip the arrow direction halfway so the user tries
        // both ways if the first doesn't reveal it.
        let attempts = 12
        for attempt in 0..<attempts {
            if attempt == attempts / 2 && direction.isEmpty { down.toggle() }
            statusMessage = "Scroll \(down ? "down" : "up") to find it…"
            OverlayWindowController.shared.showScrollArrow(
                at: scrollAnchor(), down: down,
                caption: "Scroll \(down ? "down" : "up") to find \(label)")
            if attempt == 0 { Speaker.shared.speak(baseText) }

            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard token == locateToken, isRunning else { return false }
            guard let capture = await ScreenCapturer.shared.captureActiveScreen() else { continue }
            guard token == locateToken, isRunning else { return false }

            let resolution = await CoordinateResolver.shared.resolve(
                capture: capture,
                targetLabel: step.targetLabel,
                elementDescription: step.elementDescription,
                stepInstruction: step.instruction,
                findDescription: step.findDescription,
                screenRegion: step.screenRegion,
                task: taskName,
                stepIndex: step.index,
                totalSteps: steps.count,
                cacheKey: step.labelCacheKey,
                localOnly: true,
                targetType: step.targetType,
                controlKind: step.controlKind,
                anchorText: step.anchorText,
                anchorPosition: step.anchorPosition,
                accessibleName: step.accessibleName
            )
            guard token == locateToken, isRunning else { return false }

            if let resolution = resolution {
                DebugLogger.log("ENGINE", "scroll assist: found after \(attempt + 1) checks")
                showTarget(resolution, step: step)
                return true
            }
        }

        guard token == locateToken, isRunning else { return false }
        DebugLogger.log("ENGINE", "scroll assist: timed out for '\(label)'")
        return false
    }

    /// Replaces steps from `index` onward with a fresh plan, re-indexing them.
    private func replacePlan(from index: Int, with newSteps: [Step]) {
        runLog.append("↻ Zap re-planned from step \(index + 1): \(newSteps.count) new step\(newSteps.count == 1 ? "" : "s")")
        let head = Array(steps.prefix(index))
        let renumbered = newSteps.enumerated().map { offset, s in
            Step(
                index: index + offset,
                instruction: s.instruction,
                findDescription: s.findDescription,
                targetLabel: s.targetLabel,
                elementDescription: s.elementDescription,
                action: s.action,
                key: s.key,
                screenRegion: s.screenRegion,
                targetType: s.targetType,
                controlKind: s.controlKind,
                anchorText: s.anchorText,
                anchorPosition: s.anchorPosition,
                autoAdvanceSeconds: s.autoAdvanceSeconds,
                silent: s.silent,
                advanceOnAnyClick: s.advanceOnAnyClick,
                accessibleName: s.accessibleName,
                awaitURL: s.awaitURL
            )
        }
        steps = head + renumbered
        stepCount = steps.count
    }

    /// The step with its target label swapped for a recovery relabel; every other field kept.
    static func relabelled(_ s: Step, label: String) -> Step {
        Step(
            index: s.index,
            instruction: s.instruction,
            findDescription: s.findDescription,
            targetLabel: label,
            elementDescription: s.elementDescription,
            action: s.action,
            key: s.key,
            screenRegion: s.screenRegion,
            targetType: s.targetType,
            controlKind: s.controlKind,
            anchorText: s.anchorText,
            anchorPosition: s.anchorPosition,
            autoAdvanceSeconds: s.autoAdvanceSeconds,
            silent: s.silent,
            advanceOnAnyClick: s.advanceOnAnyClick,
            accessibleName: s.accessibleName,
            awaitURL: s.awaitURL
        )
    }

    private func applyUpdatedInstruction(_ instruction: String) {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentInstruction else { return }
        currentInstruction = trimmed
        Speaker.shared.speak(trimmed)
    }

    /// Counts the run toward backing off, and hands it to History (NotchModel).
    private func reportFinished() {
        guard !taskName.isEmpty, !steps.isEmpty else { return }
        LearnerProgress.recordCompletion(of: taskName)
        var info = historyInfo
        info["fade"] = fade.rawValue
        info["helped"] = fade != .tryFirst || helpShown
        NotificationCenter.default.post(name: .zapGuideFinished, object: nil, userInfo: info)
    }

    /// What History keeps of this run: the task, its steps, what was done at each, and how it ended.
    private var historyInfo: [String: Any] {
        ["task": taskName, "app": planAppName.isEmpty ? TargetAppTracker.shared.targetName : planAppName,
         "steps": steps.map(\.instruction), "log": runLog, "outcome": runOutcome]
    }

    private func onTaskComplete() async {
        endRun("finished")
        stopBoxWatch()
        if EvalHarvest.isOn, let context = GuideClient.shared.lastPlanContext, context.task == taskName {
            EvalHarvest.savePlan(task: taskName, app: planAppName, screenContext: context.screenContext,
                                 expect: steps.map(\.targetLabel).filter { !$0.isEmpty })
        }
        state = .complete
        OverlayWindowController.shared.hideDot()
        // The notch's Done card is the one ending; no second "All done" caption here.
        statusMessage = ""
        currentInstruction = ""
        Speaker.shared.speak(L10n.t("spoken_done"))
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        isRunning = false

        reportFinished()
        // The next plan knows what was just done ("now send this photo").
        RecentTasks.shared.recordCompleted(task: taskName)

        rememberPlan()
    }

    // MARK: - ⌃⌥⌘N: confirm an off-target click, or re-check the step

    /// "That's wrong" action: re-screenshot the current step and run the
    /// recovery path (relabel or replan) so the AI can correct itself.
    func debugRelocate() {
        guard isRunning, state != .locating else {
            DebugLogger.log("ENGINE", "debugRelocate ignored (isRunning=\(isRunning) state=\(state))")
            return
        }
        // "That was the right spot, continue." If the user recently clicked AWAY
        // from the dot on THIS step, ⌃⌥⌘N means "you pointed wrong — it's where I
        // just clicked": confirm that click as ground truth (learn it)
        // and advance. This is the reliable, explicit correction the auto
        // screen-change detection can miss. No recent off-dot click → fall back to
        // the normal re-detect (fresh screenshot → recovery).
        if let last = lastOffTargetClick,
           last.stepIndex == currentStepIndex,
           Date().timeIntervalSince(last.at) < 30 {
            DebugLogger.log("ENGINE", "⌃⌥⌘N with a recent off-dot click → confirming it as the target + advancing")
            lastOffTargetClick = nil
            confirmClickAsTarget(at: last.point, stepIndex: currentStepIndex)
            return
        }
        DebugLogger.log("ENGINE", "debugRelocate → forcing fresh screenshot + Gemini recovery for step \(currentStepIndex + 1)")
        let idx = currentStepIndex
        OverlayWindowController.shared.hideDot()
        Task { await forceRecover(stepIndex: idx) }
    }

    /// EXPLICIT correction: the user clicked the real target themselves (the dot
    /// was wrong) and pressed ⌃⌥⌘N to confirm. Treat their click as ground truth —
    /// learn it (harvest-guarded label + icon pixels/location) and advance. Unlike `watchOffTargetClick` this needs NO screen-change
    /// signal: the keypress IS the confirmation, so it works even when the right
    /// control doesn't visibly change the screen (selecting an item, focusing a
    /// field). This is the user's "I fixed it, store my spot and move on" flow.
    private func confirmClickAsTarget(at clickAX: CGPoint, stepIndex: Int) {
        guard isRunning, stepIndex < steps.count else { return }
        let step = steps[stepIndex]
        let appName = TargetAppTracker.shared.targetName
        let element = AXTreeReader.shared.elementAt(axPoint: clickAX)
        let label = Self.harvestableLabel(from: element)
        DebugLogger.log("CORRECT", "user confirmed click (⌃⌥⌘N) at (\(Int(clickAX.x)),\(Int(clickAX.y))) as target for step \(stepIndex + 1) — learning '\(label ?? "(pixels only)")'")
        if let label = label, !step.labelCacheKey.isEmpty {
            GuideClient.shared.storeLabel(appName: appName, stepDescription: step.labelCacheKey, axLabel: label)
        }
        if step.targetType == .icon || step.targetLabel.isEmpty {
            learnIconPixels(at: clickAX, step: step, element: element)
        }
        harvestGround(step: step, box: nil, point: clickAX, source: "user")
        stepEnd = "you clicked it yourself and confirmed with ⌃⌥⌘N"
        currentTargetAX = clickAX
        advanceAfterClick(stepIndex: stepIndex)
    }

    private func forceRecover(stepIndex: Int) async {
        guard isRunning, stepIndex >= 0, stepIndex < steps.count else { return }
        let step = steps[stepIndex]
        currentStepIndex = stepIndex
        currentInstruction = step.instruction

        locateToken += 1
        let token = locateToken
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        currentTargetAX = nil
        pendingReveal = nil

        state = .locating
        statusMessage = "Re-checking the screen..."
        let spinner = ScreenCoordinates.cocoaToAX(NSEvent.mouseLocation)
        OverlayWindowController.shared.showLoading(at: spinner)

        guard ScreenRecordingPermission.isGranted,
              let capture = await ScreenCapturer.shared.captureActiveScreen() else {
            guard token == locateToken, isRunning else { return }
            OverlayWindowController.shared.hideDot()
            state = .manual
            statusMessage = "I couldn't read the screen. Do it yourself, then press Next."
            return
        }
        guard token == locateToken, isRunning else { return }

        // Force the recovery path (relabel / replan). Falls back to a normal
        // locate if recovery produced nothing usable.
        if await attemptRecovery(step: step, capture: capture, token: token) { return }
        guard token == locateToken, isRunning else { return }
        await locateAndShow(step: step)
    }

    // MARK: - Voice correction

    /// Spoken feedback while a guide is running (push-to-talk). The message
    /// is sent to the recovery model with a fresh screenshot so it can relabel
    /// the current step, replan the remaining steps, or otherwise correct itself,
    /// then continue from the corrected point. Simple navigation words are handled
    /// locally for an instant response.
    func applyVoiceCorrection(_ message: String) {
        guard isRunning else { return }
        clearHelp()
        let lower = message.lowercased()

        // Fast-path navigation so "next"/"go back"/"repeat" don't need a round trip.
        if lower.contains("go back") || lower.contains("previous") {
            Speaker.shared.speak(L10n.t("spoken_going_back"))
            previousStep(); return
        }
        if lower.contains("skip") || lower.contains("next step") || lower == "next" {
            Speaker.shared.speak(L10n.t("spoken_skipping"))
            nextStep(); return
        }
        if lower.contains("repeat") || lower.contains("say again") || lower.contains("show me again") {
            Speaker.shared.speak(L10n.t("spoken_again"))
            relocate(); return
        }

        DebugLogger.log("VOICE", "correction (\(message.count) chars) at step \(currentStepIndex)")
        let idx = currentStepIndex
        OverlayWindowController.shared.hideDot()
        Task { await runVoiceCorrection(stepIndex: idx, message: message) }
    }

    private func runVoiceCorrection(stepIndex: Int, message: String) async {
        guard isRunning, stepIndex >= 0, stepIndex < steps.count else { return }
        let step = steps[stepIndex]
        currentStepIndex = stepIndex
        currentInstruction = step.instruction

        locateToken += 1
        let token = locateToken
        removeClickMonitor()
        removeKeyAdvanceMonitor()
        currentTargetAX = nil
        pendingReveal = nil

        state = .locating
        statusMessage = "Got it — let me fix that..."
        let spinner = ScreenCoordinates.cocoaToAX(NSEvent.mouseLocation)
        OverlayWindowController.shared.showLoading(at: spinner)

        guard ScreenRecordingPermission.isGranted,
              let capture = await ScreenCapturer.shared.captureActiveScreen() else {
            guard token == locateToken, isRunning else { return }
            OverlayWindowController.shared.hideDot()
            state = .manual
            statusMessage = "I couldn't read the screen. Do it yourself, then press Next."
            return
        }
        guard token == locateToken, isRunning else { return }

        // Send the spoken feedback to the recovery model (relabel / replan).
        if await attemptRecovery(step: step, capture: capture, token: token, userMessage: message) { return }

        // Recovery produced nothing usable — fall back to a normal locate so the
        // guide still moves forward.
        guard token == locateToken, isRunning else { return }
        await locateAndShow(step: step)
    }

    // MARK: - Click-to-advance

    /// Installs a global click monitor. For a normal click step, a left-click
    /// on/near the dot advances. For a right-click ("Control-click") step, a
    /// right-click (or control-click) ANYWHERE advances — the user shouldn't have
    /// to also left-click the dot.
    /// `strict`: the target is an AX element with exact bounds, so only a click on it counts.
    private func installClickMonitor(target: CGPoint, targetRect: CGRect? = nil, forStep stepIndex: Int,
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

    /// A click off the current target. Every second one in a row opens the panel with where the
    /// target is, in words, "Show me again" and the field to say what's wrong.
    private func noteMiss(stepIndex: Int) {
        stepWrongClicks += 1
        guard misses.miss(), steps.indices.contains(stepIndex) else { return }
        let line = "That's not it. " + whereToLook(steps[stepIndex])
        helpLine = line
        DebugLogger.log("HELP", "\(misses.count) clicks off the target on step \(stepIndex + 1) — offering help")
        if awaitingReveal { revealNow() }
        Speaker.shared.speak(line)
        NotchModel.shared.open()
    }

    /// The step's target in words: its label or description, what it sits beside, and where.
    private func whereToLook(_ step: Step) -> String {
        let what = step.targetLabel.isEmpty
            ? ([step.elementDescription, step.findDescription, step.instruction].first { !$0.isEmpty } ?? step.instruction)
            : "“\(step.targetLabel)”"
        var line = "Look for \(what)"
        if !step.anchorText.isEmpty {
            let side = ["left": "left of", "right": "right of", "above": "above", "below": "below"][step.anchorPosition] ?? "near"
            line += " \(side) “\(step.anchorText)”"
        }
        let region = regionPhrase(step.screenRegion)
        if !region.isEmpty { line += ", " + region.prefix(1).lowercased() + region.dropFirst() }
        return line + "."
    }

    /// The user's most recent click that landed AWAY from the dot during the
    /// current step — the candidate "you pointed wrong, it's actually here" spot
    /// that ⌃⌥⌘N confirms.
    private var lastOffTargetClick: (point: CGPoint, at: Date, stepIndex: Int)?

    /// True when the step asks the user to pick among equivalent items only
    /// they can choose (which chat/contact/file/conversation). The guide can't
    /// know which one — point loosely and advance on any click. The planner
    /// may also mark these `advanceOnAnyClick`; this catches the ones it misses.
    /// A step with its own label ("Sai", "Send") is never a free choice: it is pointed at and checked.
    private func isUserChoiceStep(_ step: Step) -> Bool {
        guard step.targetLabel.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if step.advanceOnAnyClick { return true }
        let t = "\(step.instruction) \(step.elementDescription)".lowercased()
        let chooseWords = ["which chat", "the chat", "a chat", "choose a", "select the chat",
                           "which contact", "the contact", "which conversation", "the person",
                           "which file", "the file you", "which photo", "the photo you",
                           "the photo you took", "photo that just appeared", "just appeared",
                           "you just took", "thumbnail", "photo strip", "in the strip",
                           "photo you captured", "the picture you"]
        return chooseWords.contains { t.contains($0) }
    }

    // MARK: - Step-label staging (user clicks = ground truth; committed on finish)

    /// labelCacheKey → verified element label, staged during the run. Written
    /// to the step-label cache only when the guide finishes —
    /// element-level knowledge ("the + icon for playlists" → "New Playlist")
    /// that ANY future task with a similar step reuses, not just this task.
    private var stagedStepLabels: [String: String] = [:]

    /// A finished guide is remembered on this Mac: its plan, so a repeat needs no AI call,
    /// and the labels the learner's own clicks confirmed.
    private func rememberPlan() {
        guard !taskName.isEmpty, !steps.isEmpty else { return }
        if Self.shouldRemember(runLog: runLog) {
            GuideClient.shared.learnPlan(task: taskName, app: planAppName, steps: steps)
        }
        commitStagedLabels()
    }

    /// A re-planned run carries one-off steps (a cookie banner, a dialog) that a repeat
    /// would waste paid calls hunting for, so only an unchanged plan is remembered.
    static func shouldRemember(runLog: [String]) -> Bool {
        !runLog.contains { $0.hasPrefix("↻") }
    }

    private func commitStagedLabels() {
        guard !stagedStepLabels.isEmpty else { return }
        let appName = TargetAppTracker.shared.targetName
        for (key, label) in stagedStepLabels {
            GuideClient.shared.storeLabel(appName: appName, stepDescription: key, axLabel: label)
        }
        DebugLogger.log("CACHE", "committed \(stagedStepLabels.count) step label(s) to the cache")
        stagedStepLabels.removeAll()
    }

    // MARK: - Learning from the user's clicks (self-supervised correction)

    /// The user clicked somewhere OTHER than where the guide pointed while a dot/
    /// highlight was showing. If the screen visibly changes within ~1.3s, the
    /// click did something — treat the clicked element as ground truth:
    /// cache its label for this step and advance (the user just did the step
    /// their own way).
    private func watchOffTargetClick(at clickAX: CGPoint, stepIndex: Int) {
        let token = locateToken
        let before = AXTreeReader.shared.targetScreenSignature()
        let appBefore = TargetAppTracker.shared.targetName
        DebugLogger.log("CORRECT", "off-target click at (\(Int(clickAX.x)),\(Int(clickAX.y))) — watching for effect")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard self.isRunning, self.state == .showing,
                  self.currentStepIndex == stepIndex, token == self.locateToken,
                  stepIndex < self.steps.count else { return }
            // The user clicked into a DIFFERENT app (checked mail, clicked the
            // desktop). The screen changed, but that's not the step being done —
            // learning from it once cached 'desktop' as WhatsApp's search field.
            guard TargetAppTracker.shared.targetName == appBefore else {
                DebugLogger.log("CORRECT", "click switched apps (\(appBefore) → \(TargetAppTracker.shared.targetName)) — not a correction, ignoring")
                return
            }
            let after = AXTreeReader.shared.targetScreenSignature()
            guard after != before else { return } // click did nothing visible — ignore

            let step = self.steps[stepIndex]
            let appName = TargetAppTracker.shared.targetName
            let element = AXTreeReader.shared.elementAt(axPoint: clickAX)
            // HARVEST GUARD: only a real control's short label is cacheable — a
            // click on a text blob / row must not poison the label cache.
            let label = Self.harvestableLabel(from: element)
            DebugLogger.log("CORRECT", "user's click WORKED — learning '\(label ?? "(no cacheable label; pixels only)")' as the real target for step \(stepIndex + 1)")
            self.stepEnd = "you clicked “\(label ?? "something else")” yourself, not where Zap pointed"

            // 1. Label cache: next run of this step resolves to the user's
            //    element via AX and skips vision entirely.
            if let label = label, !step.labelCacheKey.isEmpty {
                GuideClient.shared.storeLabel(appName: appName,
                                                 stepDescription: step.labelCacheKey,
                                                 axLabel: label)
            }
            // 1b. ICON PIXELS: a text label is useless for an unnamed icon.
            //     Instead remember the clicked icon's PIXELS (from the BEFORE
            //     image — it may be gone now) so next run recognises it for
            //     free via perceptual hash.
            if step.targetType == .icon || step.targetLabel.isEmpty {
                self.learnIconPixels(at: clickAX, step: step, element: element)
            }
            self.harvestGround(step: step, box: nil, point: clickAX, source: "user")
            // 2. The user completed the step their own way — advance.
            self.currentTargetAX = clickAX
            self.advanceAfterClick(stepIndex: stepIndex)
        }
    }

    // MARK: - Events and eval harvest

    /// When the guide moves past the shown step, logs how it went; when a different step comes up,
    /// starts its counts afresh (a re-locate of the same step keeps them, so caps hold).
    private func noteStepOutcome(advancingTo index: Int) {
        if index > currentStepIndex, !stepLayer.isEmpty, steps.indices.contains(currentStepIndex) {
            runLog.append(Self.logLine(currentStepIndex + 1, steps[currentStepIndex].instruction, how: stepEnd,
                                       wrongClicks: stepWrongClicks, rechecks: stepRecoveries))
            DebugLogger.event("step", ["step": currentStepIndex + 1, "of": steps.count,
                                       "app": TargetAppTracker.shared.targetName, "layer": stepLayer,
                                       "firstClick": stepWrongClicks == 0, "wrongClicks": stepWrongClicks,
                                       "recoveries": stepRecoveries])
        }
        if index != countedStep {
            countedStep = index
            stepRecoveries = 0
            stepWrongClicks = 0
            stepLayer = ""
            stepEnd = ""
            coverHandled = false
            pixelRefinds = 0
            stepBoxSince = nil
        }
    }

    /// One History line: "2. Click File → you clicked “File” (after 1 wrong click)".
    static func logLine(_ n: Int, _ instruction: String, how: String, wrongClicks: Int, rechecks: Int) -> String {
        var line = "\(n). \(instruction) → \(how.isEmpty ? "done" : how)"
        if wrongClicks > 0 { line += " (after \(wrongClicks) wrong click\(wrongClicks == 1 ? "" : "s"))" }
        if rechecks > 0 { line += " (Zap re-checked the screen \(rechecks)×)" }
        return line
    }

    static func duration(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(Int(seconds)) s" : "\(Int(seconds) / 60) min \(Int(seconds) % 60) s"
    }

    /// Logs the run's outcome and lifts its model-call budget.
    private func endRun(_ outcome: String) {
        let took = Self.duration(Date().timeIntervalSince(runStarted))
        if outcome == "finished" {
            runOutcome = "Finished all \(steps.count) steps in \(took)."
        } else {
            if steps.indices.contains(currentStepIndex) {
                runLog.append("\(currentStepIndex + 1). \(steps[currentStepIndex].instruction) → stopped here")
            }
            runOutcome = "Stopped at step \(currentStepIndex + 1) of \(steps.count) after \(took)."
        }
        DebugLogger.event("task", ["outcome": outcome, "steps": steps.count, "reached": currentStepIndex + 1,
                                   "recoveries": runRecoveries, "seconds": Int(Date().timeIntervalSince(runStarted)),
                                   "app": planAppName, "fade": "\(fade)"])
        ModelClient.callBudget = nil
        DebugLogger.runID = ""
    }

    /// Eval harvest (opt-in): this step's screenshot with where the target really was.
    private func harvestGround(step: Step, box: CGRect?, point: CGPoint?, source: String) {
        guard EvalHarvest.isOn, let capture = lastStepCapture else { return }
        EvalHarvest.saveGround(capture: capture, label: step.targetLabel, instruction: step.instruction,
                               description: step.elementDescription, targetType: step.targetType.rawValue,
                               app: TargetAppTracker.shared.targetName, axBox: box, axPoint: point, source: source)
    }

    /// Crop the icon the user just clicked out of the step's BEFORE screenshot
    /// and remember its pixels and location (IconMemory), keyed by the step's
    /// icon concept, so the next run finds it by hash without asking Gemini.
    /// The before-image matters: the icon is often gone after the click
    /// (a deleted email's trash icon), so the live screen can't be used.
    private func learnIconPixels(at clickAX: CGPoint, step: Step, element: AXElementInfo?) {
        guard let capture = lastStepCapture else { return }
        let concept = step.targetLabel.isEmpty ? step.elementDescription : step.targetLabel
        // Remember WHERE it is, so next run points at it with no vision call.
        if let win = AXTreeReader.shared.targetFocusedWindowFrame() {
            IconMemory.shared.rememberLocation(app: TargetAppTracker.shared.targetName, concept: concept,
                                               axPoint: clickAX, window: win, image: capture.image, screen: capture.screen)
        }
        DebugLogger.log("CORRECT", "learned icon location for '\(concept)'")
    }

    /// Shared "click landed → move on" handler. Shows an immediate spinner at
    /// the target so the user KNOWS the click registered, then advances after
    /// a short settle (lets the next screen/dialog open before we screenshot).
    /// `checkName`: the named item the click should have opened but did not visibly show.
    private func advanceAfterClick(stepIndex: Int, checkName: String? = nil) {
        stopBoxWatch()
        removeClickMonitor()
        clearHelp()
        // Snapshot the app's windows NOW — anything that appears between this
        // click and the next locate is "the window that just opened".
        snapshotWindows()
        if let target = currentTargetAX {
            OverlayWindowController.shared.showLoading(at: target)
        } else {
            OverlayWindowController.shared.hideDot()
        }
        let next = stepIndex + 1
        Task { @MainActor in
            // Settle until the screen stops changing (animations/window opens)
            // instead of a fixed delay — faster when quick, safer when slow.
            await ScreenCapturer.shared.settleAfterAction()
            guard self.isRunning, self.currentStepIndex == stepIndex else { return }
            if let name = checkName, next < self.steps.count {
                await self.checkNamedItem(name, afterStep: stepIndex)
            } else {
                await self.executeStep(index: next)
            }
        }
    }

    /// The learner clicked where a named item ("Sai") is, but nothing under the click showed its name.
    /// Before moving on, the recovery model looks at the new screen: if a different one is open it
    /// replans from opening the named item and the first new step says so. If it can't look, Zap says
    /// it couldn't confirm and offers the panel.
    private func checkNamedItem(_ name: String, afterStep stepIndex: Int) async {
        let next = stepIndex + 1
        let step = steps[next]
        locateToken += 1
        let token = locateToken   // a correction typed or said meanwhile takes over
        state = .locating
        Speaker.shared.speak("Let me check that's \(name).")
        DebugLogger.log("VERIFY", "checking the screen shows '\(name)' before step \(next + 1)")
        var result: RecoverResult?
        if ScreenRecordingPermission.isGranted, let capture = await ScreenCapturer.shared.captureActiveScreen(),
           let (base64, size) = ScreenCapturer.compressedJPEGBase64(capture.image) {
            result = try? await GuideClient.shared.recover(
                screenshotBase64: base64, imageWidth: Int(size.width), imageHeight: Int(size.height),
                task: taskName, stepIndex: step.index, totalSteps: steps.count,
                instruction: step.instruction, targetLabel: step.targetLabel,
                userMessage: "Note: the learner was meant to open “\(name)” in the previous step and the click alone did not confirm it. If something other than “\(name)” is open, REPLAN from opening “\(name)”. If “\(name)” is open, continue with this step.")
        }
        guard token == locateToken, isRunning, currentStepIndex == stepIndex else { return }
        if let result, result.replan {
            DebugLogger.log("VERIFY", "'\(name)' is not what's open — replanning from step \(next + 1)")
            replacePlan(from: next, with: result.steps)
        }
        await executeStep(index: next)
        guard result == nil, isRunning, currentStepIndex == next else { return }
        DebugLogger.log("VERIFY", "couldn't confirm '\(name)' — offering help")
        helpLine = "I couldn't confirm you opened “\(name)”. If it's the wrong one, tell me below."
        NotchModel.shared.open()
    }

    /// True when the step asks the user to right-click / Control-click / open a
    /// context menu — so a right-click should advance it.
    private func isSecondaryClickStep(_ step: Step) -> Bool {
        let t = "\(step.instruction) \(step.elementDescription)".lowercased()
        return t.contains("right click") || t.contains("right-click")
            || t.contains("control-click") || t.contains("control click")
            || t.contains("secondary click") || t.contains("context menu")
            || t.contains("two-finger") || t.contains("two finger")
    }

    private func removeClickMonitor() {
        if let id = clickObserverId {
            KeyEventTap.shared.removeClickObserver(id)
            clickObserverId = nil
        }
    }

    // MARK: - Key-to-advance (for type / key steps)

    /// Registers an observe-only matcher (via the CGEventTap) so the step advances
    /// the moment the user presses the exact key combo — works even for system
    /// shortcuts like ⌘Space that an NSEvent global monitor never receives.
    private func installKeyComboAdvance(forStep stepIndex: Int, combo: (keyCode: CGKeyCode, flags: CGEventFlags)) {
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
    private static func modifierFlags(in text: String) -> CGEventFlags {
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
    private static func letterAfterModifier(in text: String) -> Character? {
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
    private func comboDisplayName(_ combo: (keyCode: CGKeyCode, flags: CGEventFlags)) -> String {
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

    private func installKeyAdvanceMonitor(forStep stepIndex: Int, step: Step) {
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

    private func removeKeyAdvanceMonitor() {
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

/// Clicks off the current target, in a row. Every second one brings up help; a hit or a new step resets it.
struct MissCounter {
    static let threshold = 2
    private(set) var count = 0

    /// Counts a miss; true when this one should bring up help.
    mutating func miss() -> Bool {
        count += 1
        return count.isMultiple(of: Self.threshold)
    }

    mutating func reset() { count = 0 }
}
