import AppKit
import AVFoundation
import Speech
import SwiftUI

@MainActor
final class AppCoordinator: ObservableObject {
    let pipeline = ContextPipeline()

    @Published var isRecordingContext = false
    /// True while the LLM is summarizing a just-finished Capture.
    /// The HUD uses this to render a "preparing summary…" banner so the
    /// user has clear feedback during the 5-15s gap between recording
    /// stopping and the final toast landing.
    @Published var isProcessingContext = false
    @Published var liveEnabled = false
    @Published var liveMessage: String?
    /// Compact dock expansion state (planet command bar).
    @Published var compactCommandExpanded = false

    /// Windows-parity on-screen guide: Gemini JSON step + fullscreen click-through overlay.
    @Published var liveGuideActive = false
    @Published var liveGuideBusy = false

    // Compatibility flags retained for any view bindings; opening windows is now imperative.
    @Published var showPermissions = false
    @Published var showSettings = false

    var study: StudySession { ZapNotch.shared.study }
    private var studyPanel: FloatingPanel<StudyPanelView>?
    private var revisionWindow: NSWindow?
    private var hudPanel: FloatingPanel<HUDView>?
    private var askPanel: FloatingPanel<AskInputView>?
    private var livePanel: FloatingPanel<LiveBubbleView>?
    private var chatboxPanel: FloatingPanel<ChatboxView>?
    private var permissionsWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var autoStopContextTask: Task<Void, Never>?

    /// The most recently active non-Zap app. Updated by the workspace observer
    /// installed in `setupPanels()`. We snap focus back to this app *before*
    /// capturing so the accessibility reader and screenshot describe the user's
    /// real workspace, not Zap's own HUD.
    private var lastNonZapApp: NSRunningApplication?
    private var hudWasVisibleBeforeCapture = false

    /// Floating "Recording…" pill shown during context capture so the user
    /// always sees that Zap is recording (since the main HUD is hidden then).
    let recordingIndicator = RecordingIndicator()

    private var workspaceObserver: NSObjectProtocol?
    /// One-time migration key to move existing users to the new compact
    /// planet launcher after the UX update.
    private let planetLauncherMigrationKey = "zap.migration.compactPlanetLauncher.v1"

    private var liveGuideOverlay: LiveGuideOverlayController?
    private var liveGuideVoiceListener: GuideVoiceListener?
    private var liveGuideEscapeMonitor: Any?
    private var liveGuideGoal: String = ""
    private var liveGuideStepSummaries: [String] = []
    private var liveGuideConversationId: UUID?
    /// Snapshot of settings captured at session start for consistent reads across async hops.
    private var liveGuideSettingsSnapshot: AppSettingsSnapshot?
    /// The step provider for the current session (Gemini, OpenAI, Anthropic, etc.).
    private var liveGuideProvider: LiveGuideStepProvider?
    /// Prevents stacking multiple goal prompts if the Live Guide hotkey is pressed repeatedly.
    private var liveGuideGoalPromptInFlight = false
    /// Bumped on every `startLiveGuide` / `stopLiveGuideSession`. An
    /// in-flight `liveGuideAdvanceStep` carries the generation it started
    /// with and silently drops the result if the user has since stopped
    /// (or restarted) the session — otherwise an old Gemini reply could
    /// land in a fresh overlay and add the wrong step into a new
    /// conversation.
    private var liveGuideGeneration: Int = 0

    /// One Ask-panel session (follow-ups share this History id until the panel closes).
    private var askConversationId: UUID?

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        if let liveGuideEscapeMonitor {
            NSEvent.removeMonitor(liveGuideEscapeMonitor)
        }
    }

    // MARK: - Setup

    // MARK: - Study

    /// The panel is non-activating, so the student's app keeps focus and can be read as it is.
    func showStudy() {
        ZapNotch.shared.open()
    }

    /// History lives in the notch panel now.
    func showHistory() {
        ZapNotch.shared.open(.history)
    }

    func showStudyPanel() {
        if studyPanel == nil {
            studyPanel = FloatingPanel(size: NSSize(width: 420, height: 560)) { [study] in
                StudyPanelView(
                    session: study,
                    onRevision: { [weak self] in self?.openRevision() },
                    onSettings: { [weak self] in self?.openSettingsWindow() },
                    onClose: { [weak self] in
                        self?.study.reset()
                        self?.studyPanel?.orderOut(nil)
                    })
            }
        }
        guard let panel = studyPanel else { return }
        if !panel.isVisible, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width - 16, y: area.maxY - panel.frame.height - 12))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    /// Repeat a learned task from the revision log on the real screen, as a test: the learner
    /// tries each step first and Zap points only if they wait.
    func practise(_ task: Doubt) {
        revisionWindow?.orderOut(nil)
        GuidanceEngine.shared.forcedFade = .tryFirst
        Task { await WayloModule.guide(task: task.question) }
    }

    /// A finished guide joins the revision log; a try-first run is graded (no pointing needed = remembered).
    private func recordGuidedTask(_ note: Notification) {
        guard let info = note.userInfo, let task = info["task"] as? String,
              let steps = info["steps"] as? [String], !steps.isEmpty else { return }
        let tested = (info["fade"] as? String) == GuideFade.tryFirst.rawValue
        let helped = (info["helped"] as? Bool) ?? true
        let key = WayloLocalMemory.taskKey(task)
        if var entry = study.store.doubts.first(where: { $0.steps != nil && WayloLocalMemory.taskKey($0.question) == key }) {
            entry.steps = steps
            if tested { entry.review(correct: !helped) }
            study.store.upsert(entry)
        } else {
            var entry = Doubt(app: (info["app"] as? String) ?? "", topic: task, question: task, nudge: steps[0])
            entry.steps = steps
            entry.solved = true
            study.store.upsert(entry)
        }
    }

    func openRevision() {
        if revisionWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 580),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "Zap: Revision"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: RevisionView(store: study.store) { [weak self] task in
                self?.practise(task)
            })
            window.center()
            revisionWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        revisionWindow?.makeKeyAndOrderFront(nil)
    }

    func setupPanels() {
        migrateToPlanetLauncherIfNeeded()
        NotificationCenter.default.addObserver(forName: .zapGuideFinished, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.recordGuidedTask(note) }
        }

        // The HUD dock is intentionally fixed-size — it's an at-a-glance
        // launcher, not a workspace window. Live + Ask are panels users
        // actually read content in, so we make them user-resizable and
        // persist the size so a once-tuned panel stays that way.
        hudPanel = FloatingPanel(size: HUDView.fullWidgetSize) {
            HUDView(coordinator: self)
        }
        applyHUDOverlaySize()
        askPanel = FloatingPanel(
            size: NSSize(width: 560, height: 360),
            resizeStorageKey: "zap.panel.ask.size"
        ) {
            AskInputView(coordinator: self)
        }
        livePanel = FloatingPanel(
            size: NSSize(width: 400, height: 460),
            resizeStorageKey: "zap.panel.live.size"
        ) {
            LiveBubbleView(coordinator: self)
        }
        chatboxPanel = FloatingPanel(
            size: NSSize(width: 420, height: 520),
            resizeStorageKey: "zap.panel.chatbox.size"
        ) {
            ChatboxView(coordinator: self)
        }

        // Track the user's real frontmost app so capture can describe their
        // actual workspace instead of Zap.
        if let initialApp = NSWorkspace.shared.frontmostApplication,
           initialApp.bundleIdentifier != Bundle.main.bundleIdentifier
        {
            lastNonZapApp = initialApp
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            guard app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            Task { @MainActor [weak self] in
                self?.lastNonZapApp = app
            }
        }
    }

    private func migrateToPlanetLauncherIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: planetLauncherMigrationKey) == nil else { return }
        AppSettings.shared.widgetOverlayStyle = .compactDots
        compactCommandExpanded = false
        defaults.set(true, forKey: planetLauncherMigrationKey)
    }

    // MARK: - HUD

    func toggleHUD() {
        guard let panel = hudPanel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            // Product decision: opening Zap should always land on the
            // compact planet launcher first, regardless of previously saved
            // overlay style.
            if AppSettings.shared.widgetOverlayStyle != .compactDots {
                AppSettings.shared.widgetOverlayStyle = .compactDots
            }
            compactCommandExpanded = false
            applyHUDOverlaySize()
            placeTopRight(panel)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func refreshHUDOverlay() {
        applyHUDOverlaySize()
        if let panel = hudPanel, panel.isVisible {
            placeTopRight(panel)
        }
    }

    private func applyHUDOverlaySize() {
        guard let panel = hudPanel else { return }
        let target: NSSize
        switch AppSettings.shared.widgetOverlayStyle {
        case .full:
            target = HUDView.fullWidgetSize
        case .compactDots:
            target = compactCommandExpanded ? HUDView.compactPlanetExpandedSize : HUDView.compactPlanetCollapsedSize
        }
        var frame = panel.frame
        frame.size = target
        panel.setContentSize(target)
        panel.setFrame(NSRect(origin: panel.frame.origin, size: target), display: true, animate: false)
    }

    func showAskMode() {
        askConversationId = nil
        guard let panel = askPanel else { return }
        placeNearCursor(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func showChatbox() {
        guard let panel = chatboxPanel else { return }
        placeNearCursor(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func dismissChatbox() {
        chatboxPanel?.orderOut(nil)
    }

    func dismissAsk() {
        if let id = askConversationId {
            ConversationStore.shared.finishConversation(id: id)
        }
        askConversationId = nil
        askPanel?.orderOut(nil)
    }

    /// Ask with HUD + Ask panel hidden briefly so the screenshot excludes Zap chrome (parity with Windows).
    func runStandaloneAsk(question: String, voiceTranscript: String = "") async throws -> String {

        // Await session start so activeSessionId is ready before logExchange.

        let hudWasVisible = hudPanel?.isVisible == true
        let askWasVisible = askPanel?.isVisible == true
        var didRestorePanels = false

        hudPanel?.orderOut(nil)
        askPanel?.orderOut(nil)
        if let target = lastNonZapApp, !target.isTerminated {
            target.activate(options: [])
        } else {
            NSApp.hide(nil)
        }
        try? await Task.sleep(for: .milliseconds(280))

        let queryText = question.isEmpty ? voiceTranscript : question


        var id = askConversationId
        let restorePanelsOnce: () -> Void = { [weak self] in
            guard let self else { return }
            guard !didRestorePanels else { return }
            didRestorePanels = true
            self.restoreZapPanelsAfterAskCapture(askWasVisible: askWasVisible, hudWasVisible: hudWasVisible)
        }
        do {
            let answer = try await pipeline.ask(
                question: question,
                voiceTranscript: voiceTranscript,
                standaloneConversation: &id,
                didCaptureContext: restorePanelsOnce
            )
            askConversationId = id
            restorePanelsOnce()

            return answer
        } catch {
            restorePanelsOnce()
            throw error
        }
    }

    private func restoreZapPanelsAfterAskCapture(askWasVisible: Bool, hudWasVisible: Bool) {
        if askWasVisible, let p = askPanel {
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            p.orderFrontRegardless()
        }
        if hudWasVisible, let hud = hudPanel {
            applyHUDOverlaySize()
            placeTopRight(hud)
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            hud.makeKeyAndOrderFront(nil)
        }
    }

    /// Auto-fit hooks kept for legacy callers. With the new
    /// user-resizable panels these become no-ops as soon as the user
    /// has dragged a custom size — `FloatingPanel.resizeToFitContent`
    /// short-circuits when a persisted size exists. We still clamp the
    /// frame to screen so first-time sizing never spawns offscreen.
    func resizeAskPanelToFit() {
        guard let panel = askPanel else { return }
        panel.resizeToFitContent()
        panel.setFrame(clampedFrame(panel.frame), display: true, animate: false)
    }

    func resizeLivePanelToFit() {
        guard let panel = livePanel else { return }
        panel.resizeToFitContent()
        panel.setFrame(clampedFrame(panel.frame), display: true, animate: false)
    }

    // MARK: - Permissions / Settings windows

    func openPermissionsWindow() {
        if let permissionsWindow {
            NSApp.activate(ignoringOtherApps: true)
            permissionsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let host = NSHostingController(rootView: PermissionsWizard())
        let window = NSWindow(contentViewController: host)
        window.title = "Zap — Permissions"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        permissionsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func openSettingsWindow(initialTab: SettingsTab? = nil) {
        if let settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            settingsWindow.makeKeyAndOrderFront(nil)
            if let initialTab {
                SettingsWindowHandle.shared.requestedTab = initialTab
            }
            return
        }
        if let initialTab {
            SettingsWindowHandle.shared.requestedTab = initialTab
        }
        let host = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: host)
        window.title = "Zap: Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        settingsWindow = window
        SettingsWindowHandle.shared.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Context Mode

    func toggleContextMode() async {
        if isRecordingContext {
            await stopContextCapture()
            return
        }

        // While Whisper / OCR / LLM run, a second Capture would start a new
        // session while the previous screenRecorder.stop() is still in flight,
        // so start() can no-op — audio without frames.
        if isProcessingContext { return }

        guard checkContextPermissions() else { return }


        // Yield focus back to the user's real workspace so AX reads + the
        // screenshot describe what they were doing, not Zap.
        await yieldFocusToUserWorkspace()

        do {
            try await pipeline.startContextCapture()
            isRecordingContext = true

            // Show a floating "Recording…" pill so the user can see capture is
            // happening while the main HUD is hidden.
            recordingIndicator.show(durationSeconds: 10) { [weak self] in
                Task { @MainActor in await self?.stopContextCapture() }
            }

            autoStopContextTask?.cancel()
            autoStopContextTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard let self, self.isRecordingContext else { return }
                // Spawn a *fresh* top-level task to do the actual stop
                // and processing. If we awaited stopContextCapture
                // directly here, the very first thing it does is
                // `autoStopContextTask?.cancel()` — which would cancel
                // *us* (this auto-stop task), and that cancellation
                // would propagate into every `try await` inside the
                // pipeline (Whisper, the LLM URLSession, OCR), turning
                // the bundle into a wall of `Swift.CancellationError`s.
                Task { @MainActor [weak self] in await self?.stopContextCapture() }
            }
        } catch {
            pipeline.toastMessage = "Context failed: \(error.localizedDescription)"
            await restoreHUDAfterCapture()
        }
    }

    private func stopContextCapture() async {
        autoStopContextTask?.cancel()
        autoStopContextTask = nil

        // Don't hide the recording pill yet — swap it to a "thinking" pill.
        // Whisper + OCR + the LLM summary still need 5-15s to finish, and
        // before this fix the pill vanished here, leaving the user
        // staring at a blank screen until the HUD eventually reappeared.
        recordingIndicator.switchToProcessing(label: "Preparing summary…")

        // Snapshot every signal that depends on the user's app being
        // frontmost (AX text, AX metadata, fallback screenshot, audio,
        // SCStream frames) BEFORE we restore the HUD. If we did the
        // restore first, by the time the pipeline gets to its AX reads
        // and one-shot screenshot fallback, Zap itself would be the
        // frontmost app — so the bundle would describe Zap's own UI
        // ("App: Zap", on-screen text full of "Preparing summary…")
        // instead of the user's workspace.
        let snapshot: ContextPipeline.ImmediateSnapshot? = isRecordingContext
            ? pipeline.captureImmediateSnapshot()
            : nil

        // Flip the state pair atomically BEFORE bringing the HUD back up
        // so the user never sees a single-frame "Recording…" → blank →
        // "Preparing summary…" flicker. Previously we restored the HUD
        // first (which sleeps 120ms inside) and only then set
        // isProcessingContext = true; the HUD rendered with both flags
        // false during that window and the banner blinked.
        if snapshot != nil {
            isRecordingContext = false
            isProcessingContext = true
        } else if isRecordingContext {
            isRecordingContext = false
        }

        // Reopen the HUD now so the success / error toast that
        // ContextPipeline.showToast posts has somewhere to render.
        await restoreHUDAfterCapture()

        var bundle: ContextBundle?
        if let snapshot {
            bundle = try? await pipeline.processCapturedSnapshot(snapshot)
            isProcessingContext = false
        }

        recordingIndicator.hide()

        // System notification so the user gets pinged even if they're
        // in another app right now and the HUD isn't in their field of
        // view. This is the "task confirmed done" the user asked for.
        if let bundle {
            if bundle.llmError != nil {
                SystemNotifier.notify(
                    title: "Zap — Context copied",
                    body: "Saved without an LLM summary (Zap is using a local fallback). Paste anywhere."
                )
            } else {
                SystemNotifier.notify(
                    title: "Zap — Context copied",
                    body: "Summary on your clipboard. Paste into ChatGPT, Claude, or Cursor."
                )
            }

        } else {
            // No bundle came back (capture errored or got cancelled). Drop
            // the session id so we don't leave dangling records.
        }
    }

    /// Hides every Zap floating window and activates the user's last non-Zap
    /// app, so the accessibility reader and screenshot pipeline describe the
    /// user's real workspace instead of Zap itself.
    private func yieldFocusToUserWorkspace() async {
        hudWasVisibleBeforeCapture = hudPanel?.isVisible == true
        hudPanel?.orderOut(nil)
        askPanel?.orderOut(nil)
        // We *don't* hide livePanel — voice Live mode wants its bubble visible.

        if let target = lastNonZapApp, !target.isTerminated {
            target.activate(options: [])
        } else {
            // If we don't have a remembered app, at least deactivate ourselves
            // so the OS picks the next-most-recently-frontmost app.
            NSApp.hide(nil)
        }
        // Give macOS a moment to actually move focus before we read AX / capture.
        try? await Task.sleep(for: .milliseconds(220))
    }

    private func restoreHUDAfterCapture() async {
        try? await Task.sleep(for: .milliseconds(120))
        if hudWasVisibleBeforeCapture, let panel = hudPanel {
            applyHUDOverlaySize()
            placeTopRight(panel)
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
        hudWasVisibleBeforeCapture = false
    }

    private func checkContextPermissions() -> Bool {
        if !PermissionChecker.hasScreenRecordingPermission {
            pipeline.toastMessage = "Grant Screen Recording → Permissions."
            openPermissionsWindow()
            PermissionChecker.requestScreenRecordingPermission()
            return false
        }
        if !PermissionChecker.isAccessibilityTrusted {
            pipeline.toastMessage = "Grant Accessibility → Permissions."
            openPermissionsWindow()
            return false
        }
        switch PermissionChecker.microphoneStatus {
        case .authorized:
            break
        case .notDetermined:
            pipeline.toastMessage = "Grant Microphone → Permissions."
            openPermissionsWindow()
            PermissionChecker.requestMicrophone { _ in }
            return false
        case .denied, .restricted:
            pipeline.toastMessage = "Grant Microphone → Permissions."
            openPermissionsWindow()
            return false
        @unknown default:
            pipeline.toastMessage = "Check Microphone permission → Permissions."
            openPermissionsWindow()
            return false
        }
        switch PermissionChecker.speechAuthorizationStatus {
        case .authorized:
            break
        case .notDetermined:
            pipeline.toastMessage = "Grant Speech Recognition → Permissions."
            openPermissionsWindow()
            PermissionChecker.requestSpeechRecognition { _ in }
            return false
        case .denied, .restricted:
            pipeline.toastMessage = "Grant Speech Recognition → Permissions."
            openPermissionsWindow()
            return false
        @unknown default:
            pipeline.toastMessage = "Check Speech Recognition permission → Permissions."
            openPermissionsWindow()
            return false
        }
        return true
    }

    // MARK: - Chatbox command router

    /// Called by ChatboxViewModel to process a command and return a result for the chat UI.
    func runChatboxCommand(_ command: String) async -> ChatboxCommandResult {
        let normalized = command.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return .error("Empty command.") }

        // Auto-detect task intent → route to Live Guide immediately.
        if looksLikeTaskRequest(normalized) {
            return await executeChatboxIntent(.launchGuide, originalCommand: command)
        }

        // AI classification for ambiguous commands
        if let ai = await classifyUnifiedCommandWithAI(command),
           ai.confidence >= 0.62
        {
            return await executeChatboxIntent(ai.intent, originalCommand: command)
        }

        // Deterministic fallback for explicit commands
        if normalized.contains("guide") {
            return await executeChatboxIntent(.launchGuide, originalCommand: command)
        }
        if normalized.contains("ask") || normalized.contains("question") || normalized.contains("explain") {
            return await executeChatboxIntent(.openAsk, originalCommand: command)
        }
        if normalized.contains("live chat") || normalized == "live" || normalized.contains("start live") {
            return await executeChatboxIntent(.startLiveChat, originalCommand: command)
        }
        if normalized.contains("make context") || normalized.contains("create context")
            || normalized.contains("capture context") || normalized == "context"
        {
            return await executeChatboxIntent(.makeContext, originalCommand: command)
        }
        if normalized.contains("summar") || normalized.contains("what's on screen") || normalized.contains("read this") {
            return await executeChatboxIntent(.summarize, originalCommand: command)
        }
        if normalized.contains("translat") {
            return await executeChatboxIntent(.translate, originalCommand: command)
        }
        if normalized.contains("dictate") || normalized.contains("type for me") {
            return await executeChatboxIntent(.dictate, originalCommand: command)
        }
        if normalized.contains("focus") || normalized.contains("do not disturb") || normalized.contains("minimize") {
            return await executeChatboxIntent(.focusMode, originalCommand: command)
        }
        if normalized.contains("history") || normalized.contains("recent") || normalized.contains("past") {
            return await executeChatboxIntent(.showHistory, originalCommand: command)
        }
        if normalized.contains("help") || normalized.contains("what can you do") || normalized.contains("commands") {
            return await executeChatboxIntent(.showHelp, originalCommand: command)
        }
        if normalized.contains("setting") {
            return await executeChatboxIntent(.openSettings, originalCommand: command)
        }
        if normalized.contains("permission") {
            return await executeChatboxIntent(.openPermissions, originalCommand: command)
        }

        // Fallback: treat as general chat
        return await runChatFallback(command)
    }

    /// Fast heuristic: does the text look like a task the user wants to accomplish?
    private func looksLikeTaskRequest(_ lower: String) -> Bool {
        let taskPrefixes = [
            "help me", "i want to", "i need to", "i wanna",
            "show me how to", "how do i", "how can i", "how to",
            "walk me through", "guide me", "take me to",
            "can you help me", "please help me", "mujhe help karo",
            "mujhe sikhao", "mujhe batao kaise", "kaise karu",
            "i need help", "help with",
            "book me", "get me", "find me", "show me", "make me",
            "send me", "order me", "buy me", "search for",
            "open the", "go to the", "navigate to",
        ]

        // "do X" imperative verbs at the start of the sentence.
        let imperativeStarts = [
            "book ", "subscribe ", "unsubscribe ", "download ", "upload ",
            "install ", "uninstall ", "sign up", "sign in", "log in",
            "log out", "create ", "delete ", "remove ", "send ",
            "forward ", "reply ", "share ", "post ", "update ",
            "set up", "setup ", "configure ", "connect ", "enable ",
            "disable ", "turn on", "turn off", "activate ", "deactivate ",
            "pay ", "transfer ", "recharge ", "top up",
            "open ", "close ", "search ", "find ", "buy ", "order ",
        ]

        for prefix in taskPrefixes {
            if lower.hasPrefix(prefix) || lower.contains(" " + prefix) {
                return true
            }
        }

        for verb in imperativeStarts {
            if lower.hasPrefix(verb) {
                return true
            }
        }

        return false
    }

    private func executeChatboxIntent(_ intent: UnifiedCommandIntent, originalCommand: String) async -> ChatboxCommandResult {
        switch intent {
        case .launchGuide:
            let goal = originalCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            if !goal.isEmpty, goal.lowercased() != "guide" {
                Task { @MainActor in
                    await self.startLiveGuide(goal: goal)
                }
            } else {
                handleLiveGuideShortcut()
            }
            return .featureLaunched(tag: .guide, feedback: "Starting guide for: \(originalCommand)")
        case .openAsk:
            showAskMode()
            return .featureLaunched(tag: .ask, feedback: "Ask panel opened. Type your question about the screen.")
        case .startLiveChat:
            if !liveEnabled { toggleLiveMode() }
            return .featureLaunched(tag: .liveChat, feedback: "Voice Live started. Speak naturally — Zap will listen, look at your screen, and answer aloud.")
        case .makeContext:
            Task { await makeContextNowFromCommand() }
            return .featureLaunched(tag: .capture, feedback: "Capturing screen context… It'll be copied to your clipboard in a few seconds.")
        case .summarize:
            let summary = await runSummarizeFromChatbox()
            return .chatResponse(summary)
        case .translate:
            let translation = await runTranslateFromChatbox()
            return .chatResponse(translation)
        case .dictate:
            return .featureLaunched(tag: .dictate, feedback: "Dictation mode: use the mic button to speak. Your words will be transcribed and copied to clipboard.")
        case .focusMode:
            hudPanel?.orderOut(nil)
            chatboxPanel?.orderOut(nil)
            return .featureLaunched(tag: .focus, feedback: "Focus mode activated. All Zap panels hidden. Use your hotkey to bring Zap back.")
        case .showHistory:
            showHistory()
            return .featureLaunched(tag: .history, feedback: "Opened your conversation history.")
        case .showHelp:
            let helpText = """
            Here's what I can do:

            **guide** — Step-by-step on-screen guidance (powered by Gemini)
            **ask** — Ask a question about what's on your screen
            **live chat** — Continuous voice conversation with screen awareness
            **capture** — Record screen context and copy to clipboard
            **summarize** — Quick summary of what's currently on screen
            **translate** — Translate on-screen content
            **dictate** — Voice-to-text, copied to clipboard
            **focus** — Hide all Zap panels
            **history** — View past conversations
            **settings** — Open preferences
            **help** — Show this guide

            Or just type any question and I'll chat with you!
            """
            return .featureLaunched(tag: .help, feedback: helpText)
        case .openSettings:
            openSettingsWindow()
            return .featureLaunched(tag: .settings, feedback: "Settings window opened.")
        case .openPermissions:
            openPermissionsWindow()
            return .featureLaunched(tag: .permissions, feedback: "Permissions wizard opened.")
        case .chat:
            return await runChatFallback(originalCommand)
        case .unknown:
            return await runChatFallback(originalCommand)
        }
    }

    /// One-shot screen summarize directly into the chatbox.
    private func runSummarizeFromChatbox() async -> String {
        let settings = AppSettings.shared.snapshot()
        let image = DisplaySnapshot.snapshot(for: settings.captureRegion)
        let images = image.map { [$0] } ?? []
        let axText = AccessibilityReader.focusedWindowText()
        let meta = AccessibilityReader.focusedWindowMetadata()

        var input = VisionLLMInput(
            userPrompt: "Briefly summarize what is currently visible on the screen.",
            voiceTranscript: "",
            onScreenTextAX: axText,
            onScreenTextOCR: "",
            images: images,
            windowTitle: meta.title,
            appName: meta.appName
        )
        input.responseLanguageCode = "en-IN"

        let provider = LLMProviderFactory.provider(for: settings.llmBackend)
        do {
            return try await provider.answerQuestion(
                question: "Summarize what is on the screen right now.",
                input: input,
                settings: settings
            )
        } catch {
            return "Could not summarize: \(error.localizedDescription)"
        }
    }

    /// Translate on-screen text into the user's language.
    private func runTranslateFromChatbox() async -> String {
        let settings = AppSettings.shared.snapshot()
        let image = DisplaySnapshot.snapshot(for: settings.captureRegion)
        let images = image.map { [$0] } ?? []
        let axText = AccessibilityReader.focusedWindowText()
        let meta = AccessibilityReader.focusedWindowMetadata()

        var input = VisionLLMInput(
            userPrompt: "Translate the text visible on the screen into English. If the text is already in English, translate it into Hindi.",
            voiceTranscript: "",
            onScreenTextAX: axText,
            onScreenTextOCR: "",
            images: images,
            windowTitle: meta.title,
            appName: meta.appName
        )
        input.responseLanguageCode = "en-IN"

        let provider = LLMProviderFactory.provider(for: settings.llmBackend)
        do {
            return try await provider.answerQuestion(
                question: "Translate the visible on-screen text.",
                input: input,
                settings: settings
            )
        } catch {
            return "Could not translate: \(error.localizedDescription)"
        }
    }

    /// General chat fallback — send the user's message to the LLM without screen context.
    private func runChatFallback(_ message: String) async -> ChatboxCommandResult {
        let settings = AppSettings.shared.snapshot()
        let provider = LLMProviderFactory.provider(for: settings.llmBackend)

        let input = VisionLLMInput(
            userPrompt: message,
            voiceTranscript: "",
            onScreenTextAX: "",
            onScreenTextOCR: "",
            images: [],
            windowTitle: nil,
            appName: nil
        )

        do {
            let response = try await provider.answerQuestion(
                question: message,
                input: input,
                settings: settings
            )
            return .chatResponse(response)
        } catch {
            return .error("Could not get a response: \(error.localizedDescription)")
        }
    }

    // MARK: - Live Mode

    /// Tracks the in-flight start task so a rapid second tap on Live can't
    /// double-start a session.
    private var liveStartTask: Task<Void, Never>?

    /// Pause the live voice session and switch to the chatbox.
    func pauseLiveAndShowChatbox() {
        pipeline.voiceLive.stop()
        liveEnabled = false
        livePanel?.orderOut(nil)
        showChatbox()
    }

    func toggleLiveMode() {
        // Cancel any in-flight start; treat that as the "stop" intent.
        if let task = liveStartTask {
            task.cancel()
            liveStartTask = nil
            pipeline.voiceLive.stop()
            liveEnabled = false
            livePanel?.orderOut(nil)
            return
        }

        if liveEnabled {
            pipeline.voiceLive.stop()
            liveEnabled = false
            livePanel?.orderOut(nil)
            return
        }

        guard checkContextPermissions() else { return }
        guard confirmLiveModeIfFirstRun() else { return }


        // Start session before setting up voice callbacks so activeSessionId is
        // ready when the first onTurnCompleted fires. We wrap in liveStartTask
        // so the async hop doesn't block the main thread's UI setup below.

        if let panel = livePanel {
            placeAnchoredToFocusedWindow(panel)
            panel.makeKeyAndOrderFront(nil)
        }

        pipeline.voiceLive.onGuideRequest = { [weak self] goal in
            guard let self else { return false }
            guard !self.liveGuideActive else { return false }
            Task { @MainActor in
                await self.startLiveGuideFromVoice(goal: goal)
            }
            return true
        }

        pipeline.voiceLive.onTurnCompleted = { [weak self] question, response in
            guard let self else { return }
            self.autoTriggerGuideFromLiveResponse(question: question, response: response)
        }

        liveStartTask = Task { @MainActor in
            defer { liveStartTask = nil }
            await Self.warmUpMicAndSpeech()
            if Task.isCancelled { return }
            do {
                try await pipeline.voiceLive.start(onAutoStop: { [weak self] in
                    guard let self else { return }
                    self.liveEnabled = false
                    self.livePanel?.orderOut(nil)
                    self.pipeline.toastMessage = "Voice Live session ended. Restart from the HUD if you want more."
                })
                if Task.isCancelled {
                    pipeline.voiceLive.stop()
                    return
                }
                liveEnabled = true
            } catch {
                pipeline.toastMessage = "Live failed: \(error.localizedDescription)"
                liveEnabled = false
                livePanel?.orderOut(nil)
            }
        }
    }

    /// Routes short natural-language commands from the compact planet dock.
    /// Supported:
    /// - guide
    /// - ask
    /// - live chat
    /// - make context
    /// - settings / permissions
    ///
    /// The first pass is AI intent classification. If that fails or is low
    /// confidence, we fall back to deterministic keyword routing.
    func runUnifiedCommand(_ raw: String) async {
        let command = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        let normalized = command.lowercased()

        if let ai = await classifyUnifiedCommandWithAI(command),
           ai.confidence >= 0.62
        {
            if executeUnifiedIntent(ai.intent) { return }
        }

        // Deterministic fallback when AI is unavailable / low confidence.
        if normalized.contains("guide") {
            _ = executeUnifiedIntent(.launchGuide)
            return
        }
        if normalized.contains("ask") || normalized.contains("question") || normalized.contains("explain") {
            _ = executeUnifiedIntent(.openAsk)
            return
        }
        if normalized.contains("live chat") || normalized == "live" || normalized.contains("start live") {
            _ = executeUnifiedIntent(.startLiveChat)
            return
        }
        if normalized.contains("make context")
            || normalized.contains("create context")
            || normalized.contains("capture context")
            || normalized == "context"
        {
            _ = executeUnifiedIntent(.makeContext)
            return
        }
        if normalized.contains("summar") || normalized.contains("what's on screen") || normalized.contains("read this") {
            _ = executeUnifiedIntent(.summarize)
            return
        }
        if normalized.contains("translat") {
            _ = executeUnifiedIntent(.translate)
            return
        }
        if normalized.contains("dictate") || normalized.contains("type for me") {
            _ = executeUnifiedIntent(.dictate)
            return
        }
        if normalized.contains("focus") || normalized.contains("do not disturb") || normalized.contains("minimize") {
            _ = executeUnifiedIntent(.focusMode)
            return
        }
        if normalized.contains("history") || normalized.contains("recent") || normalized.contains("past") {
            _ = executeUnifiedIntent(.showHistory)
            return
        }
        if normalized.contains("help") || normalized.contains("what can you do") || normalized.contains("commands") {
            _ = executeUnifiedIntent(.showHelp)
            return
        }
        if normalized.contains("setting") {
            _ = executeUnifiedIntent(.openSettings)
            return
        }
        if normalized.contains("permission") {
            _ = executeUnifiedIntent(.openPermissions)
            return
        }

        pipeline.toastMessage = "Try: guide, ask, live chat, capture, summarize, help."
    }

    private func makeContextNowFromCommand() async {
        guard !isRecordingContext, !isProcessingContext else { return }
        guard checkContextPermissions() else { return }


        await yieldFocusToUserWorkspace()
        do {
            try await pipeline.startContextCapture()
            isRecordingContext = true
            recordingIndicator.show(durationSeconds: 4) { [weak self] in
                Task { @MainActor in await self?.stopContextCapture() }
            }
            try? await Task.sleep(for: .seconds(4))
            guard isRecordingContext else { return }
            await stopContextCapture()
        } catch {
            pipeline.toastMessage = "Context failed: \(error.localizedDescription)"
            await restoreHUDAfterCapture()
        }
    }

    private enum UnifiedCommandIntent: String {
        case launchGuide = "launch_guide"
        case openAsk = "open_ask"
        case startLiveChat = "start_live_chat"
        case makeContext = "make_context"
        case summarize
        case translate
        case dictate
        case focusMode = "focus_mode"
        case showHistory = "show_history"
        case showHelp = "show_help"
        case openSettings = "open_settings"
        case openPermissions = "open_permissions"
        case chat
        case unknown
    }

    private struct UnifiedIntentDecision {
        let intent: UnifiedCommandIntent
        let confidence: Double
    }

    private func executeUnifiedIntent(_ intent: UnifiedCommandIntent) -> Bool {
        switch intent {
        case .launchGuide:
            handleLiveGuideShortcut()
            return true
        case .openAsk:
            showAskMode()
            return true
        case .startLiveChat:
            if !liveEnabled { toggleLiveMode() }
            return true
        case .makeContext:
            Task { await makeContextNowFromCommand() }
            return true
        case .summarize:
            Task { await runSummarizeFromChatbox() }
            return true
        case .translate:
            Task { await runTranslateFromChatbox() }
            return true
        case .dictate:
            return true
        case .focusMode:
            hudPanel?.orderOut(nil)
            chatboxPanel?.orderOut(nil)
            return true
        case .showHistory:
            showHistory()
            return true
        case .showHelp:
            return true
        case .openSettings:
            openSettingsWindow()
            return true
        case .openPermissions:
            openPermissionsWindow()
            return true
        case .chat, .unknown:
            return false
        }
    }

    private func classifyUnifiedCommandWithAI(_ command: String) async -> UnifiedIntentDecision? {
        let settings = AppSettings.shared.snapshot()
        let provider = LLMProviderFactory.provider(for: settings.llmBackend)
        let prompt = """
        You are Zap's command router.
        Classify the user's command into exactly one intent.
        Return JSON only, with no markdown:
        {"intent":"launch_guide|open_ask|start_live_chat|make_context|summarize|translate|dictate|focus_mode|show_history|show_help|open_settings|open_permissions|chat|unknown","confidence":0.0}

        Rules:
        - "guide", "help me do this", "walk me through" => launch_guide
        - "ask", "question", "explain this" => open_ask
        - "live", "live chat", "talk to me" => start_live_chat
        - "make context", "capture context", "create context" => make_context
        - "summarize", "what's on screen", "read this", "describe screen" => summarize
        - "translate", "translate this" => translate
        - "dictate", "type for me", "write what I say" => dictate
        - "focus", "hide", "do not disturb", "minimize" => focus_mode
        - "history", "recent", "show past", "past conversations" => show_history
        - "help", "what can you do", "commands", "features" => show_help
        - settings/preferences/configuration => open_settings
        - permission/microphone/screen recording access => open_permissions
        - Any other conversational message, greeting, general question => chat with confidence 0.7
        - If truly unclear => unknown with confidence below 0.6

        User command: "\(escapeForPrompt(command))"
        """.trimmingCharacters(in: .whitespacesAndNewlines)

        var input = VisionLLMInput(
            userPrompt: prompt,
            voiceTranscript: "",
            onScreenTextAX: "",
            onScreenTextOCR: "",
            images: [],
            windowTitle: nil,
            appName: nil
        )
        input.responseLanguageCode = "en-IN"

        do {
            let raw = try await provider.answerQuestion(question: prompt, input: input, settings: settings)
            guard let object = Self.extractFirstJSONObject(from: raw),
                  let data = object.data(using: .utf8),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }

            let intentRaw = (json["intent"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
            let confidence = (json["confidence"] as? NSNumber)?.doubleValue
                ?? (json["confidence"] as? Double)
                ?? 0.0
            let intent = UnifiedCommandIntent(rawValue: intentRaw) ?? .unknown
            return UnifiedIntentDecision(intent: intent, confidence: confidence)
        } catch {
            return nil
        }
    }

    private func escapeForPrompt(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func extractFirstJSONObject(from raw: String) -> String? {
        guard let start = raw.firstIndex(of: "{") else { return nil }
        var depth = 0
        for idx in raw[start...].indices {
            let c = raw[idx]
            if c == "{" { depth += 1 }
            if c == "}" {
                depth -= 1
                if depth == 0 {
                    return String(raw[start ... idx])
                }
            }
        }
        return nil
    }

    private static func warmUpMicAndSpeech() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            AVCaptureDevice.requestAccess(for: .audio) { _ in cont.resume() }
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in cont.resume() }
        }
        // Give the audio subsystem one tick to come up.
        try? await Task.sleep(for: .milliseconds(200))
    }

    // MARK: - Live Guide (integrated with Live Chat)

    /// Automatically triggers a guide overlay step when the Live Chat AI
    /// response looks like it's instructing the user to interact with the UI,
    /// OR when the user's question sounds like a multi-step task request.
    private func autoTriggerGuideFromLiveResponse(question: String, response: String) {
        let responseLower = response.lowercased()
        let questionLower = question.lowercased()

        let responseHasAction = responseLower.contains("click") || responseLower.contains("tap")
            || responseLower.contains("press") || responseLower.contains("select")
            || responseLower.contains("open") || responseLower.contains("go to")
            || responseLower.contains("navigate") || responseLower.contains("choose")
            || responseLower.contains("drag") || responseLower.contains("toggle")
            || responseLower.contains("check") || responseLower.contains("uncheck")
            || responseLower.contains("type") || responseLower.contains("enter")

        let questionIsTask = questionLower.contains("help me")
            || questionLower.contains("how do i")
            || questionLower.contains("how to")
            || questionLower.contains("i want to")
            || questionLower.contains("i need to")
            || questionLower.contains("show me how")
            || questionLower.contains("walk me through")
            || questionLower.contains("guide me")

        guard responseHasAction || questionIsTask else { return }

        Task {
            if !liveGuideActive {
                await startLiveGuideFromVoice(goal: question)
            } else {
                await liveGuideAdvanceStep()
            }
        }
    }

    /// Starts a guide session directly from voice — no prompt dialog, stops live voice,
    /// and immediately begins step-by-step guidance for the spoken goal.
    private func startLiveGuideFromVoice(goal: String) async {
        // Let the calling processTurn() fully return before we tear down
        // the audio engine — otherwise stop() kills resources mid-stack.
        try? await Task.sleep(for: .milliseconds(50))
        pipeline.voiceLive.stop()
        liveEnabled = false
        livePanel?.orderOut(nil)
        await startLiveGuideQuiet(goal: goal)
    }

    /// Starts a guide session without prompting for a goal (used by Live Chat auto-trigger).
    private func startLiveGuideQuiet(goal: String) async {
        await WayloModule.guide(task: goal)
    }

    private func startLegacyLiveGuideQuiet(goal: String) async {
        guard checkContextPermissions() else {
            pipeline.toastMessage = "Grant permissions first — tap the lock icon."
            return
        }
        let settings = AppSettings.shared
        let snap = settings.snapshot()
        let backend = snap.llmBackend
        let provider = LiveGuideStepProviderFactory.provider(for: backend)
        guard provider.isConfigured(settings: snap) else {
            pipeline.toastMessage = "Add an API key in Settings to use Live Guide."
            return
        }

        liveGuideSettingsSnapshot = snap
        liveGuideProvider = provider
        liveGuideGoal = goal
        liveGuideStepSummaries = []
        liveGuideConversationId = ConversationStore.shared.beginConversation(
            kind: .liveGuide,
            provider: backend.displayName,
            title: String(goal.prefix(80)),
            claimActiveSlot: false
        )
        liveGuideActive = true
        liveGuideGeneration &+= 1
        let overlay = LiveGuideOverlayController()
        liveGuideOverlay = overlay
        overlay.prepareIfNeeded()
        installLiveGuideEscapeMonitor()
        startGuideVoiceListener()
        await liveGuideAdvanceStep()
    }

    /// Hotkey / HUD entry: if a session is active, request the next step; otherwise prompt for a goal and start.
    func handleLiveGuideShortcut() {
        if liveGuideActive {
            Task { await liveGuideAdvanceStep() }
            return
        }
        guard !liveGuideGoalPromptInFlight else { return }
        liveGuideGoalPromptInFlight = true
        Task { @MainActor in
            defer { liveGuideGoalPromptInFlight = false }
            guard let raw = await Self.promptLiveGuideGoalAsync(),
                  !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return }
            let goal = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            await startLiveGuide(goal: goal)
        }
    }

    func stopLiveGuideSession() {
        liveGuideGeneration &+= 1
        if let liveGuideEscapeMonitor {
            NSEvent.removeMonitor(liveGuideEscapeMonitor)
            self.liveGuideEscapeMonitor = nil
        }
        liveGuideVoiceListener?.stop()
        liveGuideVoiceListener = nil
        liveGuideOverlay?.hide()
        liveGuideOverlay = nil
        liveGuideActive = false
        liveGuideBusy = false
        if let id = liveGuideConversationId {
            ConversationStore.shared.finishConversation(id: id)
        }
        liveGuideConversationId = nil
        liveGuideStepSummaries.removeAll()
        liveGuideGoal = ""
        liveGuideSettingsSnapshot = nil
        liveGuideProvider = nil
    }

    // MARK: - Guide Voice Listener

    private func startGuideVoiceListener() {
        liveGuideVoiceListener?.stop()
        let listener = GuideVoiceListener()
        listener.onCommand = { [weak self] command in
            guard let self, self.liveGuideActive else { return }
            switch command {
            case .next:
                Task { await self.liveGuideAdvanceStep() }
            case .stop:
                self.stopLiveGuideSession()
            }
        }
        liveGuideVoiceListener = listener
        listener.start()
    }

    private func installLiveGuideEscapeMonitor() {
        if liveGuideEscapeMonitor != nil { return }
        liveGuideEscapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return } // Esc
            Task { @MainActor in
                self?.stopLiveGuideSession()
            }
        }
    }

    /// Guides toward a goal with the guide engine (Guide/), which replaced the single-step Live Guide.
    func startLiveGuide(goal: String) async {
        await WayloModule.guide(task: goal)
    }

    func startLegacyLiveGuide(goal: String) async {
        guard checkContextPermissions() else {
            return
        }


        let settings = AppSettings.shared
        let snap = settings.snapshot()
        let backend = snap.llmBackend
        let provider = LiveGuideStepProviderFactory.provider(for: backend)

        guard provider.isConfigured(settings: snap) else {
            pipeline.toastMessage = "Live Guide needs a valid \(backend.displayName) API key. Open Settings → AI Provider to configure it."
            return
        }

        liveGuideSettingsSnapshot = snap
        liveGuideProvider = provider
        liveGuideGoal = goal
        liveGuideStepSummaries = []
        liveGuideConversationId = ConversationStore.shared.beginConversation(
            kind: .liveGuide,
            provider: backend.displayName,
            title: String(goal.prefix(80)),
            claimActiveSlot: false
        )
        liveGuideActive = true
        liveGuideGeneration &+= 1
        let overlay = LiveGuideOverlayController()
        liveGuideOverlay = overlay
        overlay.prepareIfNeeded()
        installLiveGuideEscapeMonitor()
        startGuideVoiceListener()
        await liveGuideAdvanceStep()
    }

    func liveGuideAdvanceStep() async {
        guard liveGuideActive else { return }
        if liveGuideBusy { return }
        guard let provider = liveGuideProvider else { return }
        let snap = AppSettings.shared.snapshot()
        let generation = liveGuideGeneration
        liveGuideBusy = true
        liveGuideOverlay?.model.setThinking()
        defer {
            if generation == liveGuideGeneration { liveGuideBusy = false }
        }

        // Collect accessibility elements BEFORE hiding overlay (so we read the real UI).
        let overlayScreen = liveGuideOverlay?.currentScreen
        let axElements: [AccessibilityReader.UIElementInfo] = {
            guard let screen = overlayScreen ?? NSScreen.main else { return [] }
            return AccessibilityReader.collectInteractableElements(on: screen)
        }()

        liveGuideOverlay?.orderOutForScreenCapture()
        try? await Task.sleep(for: .milliseconds(280))
        if generation != liveGuideGeneration { return }

        guard let pair = DisplaySnapshot.liveGuideSnapshot(for: AppSettings.shared.captureRegion) else {
            guard generation == liveGuideGeneration else { return }
            liveGuideOverlay?.orderFrontAfterScreenCapture()
            pipeline.toastMessage = "Live Guide: could not capture the screen."
            liveGuideOverlay?.model.setError("Screen capture failed.")
            stopLiveGuideSession()
            return
        }

        guard generation == liveGuideGeneration else { return }
        liveGuideOverlay?.alignToScreen(pair.overlayScreen)
        var image = pair.image
        image = DisplaySnapshot.letterbox(image, to: pair.overlayScreen.frame.size)

        liveGuideOverlay?.orderFrontAfterScreenCapture()

        let maxEdge: CGFloat = 2048
        guard let pack = await LLMImageEncoding.jpegDataAndPixelSize(from: image, maxDimension: maxEdge, compression: 0.92) else {
            guard generation == liveGuideGeneration else { return }
            pipeline.toastMessage = "Live Guide: could not prepare the screenshot."
            liveGuideOverlay?.model.setError("Could not encode screenshot.")
            stopLiveGuideSession()
            return
        }

        if generation != liveGuideGeneration { return }

        let axMap = AccessibilityReader.elementMapForPrompt(
            elements: axElements,
            screenFrame: pair.overlayScreen.frame
        )

        let request = LiveGuideStepRequest(
            goal: liveGuideGoal,
            priorStepSummaries: liveGuideStepSummaries,
            image: image,
            imagePixelWidth: pack.width,
            imagePixelHeight: pack.height,
            priorStepsCompleted: liveGuideStepSummaries.count,
            accessibilityElementMap: axMap
        )

        do {
            let result = try await provider.fetchNextStep(request: request, settings: snap)
            guard generation == liveGuideGeneration else { return }
            liveGuideStepSummaries.append(result.instruction)
            if let cid = liveGuideConversationId {
                let meta = AccessibilityReader.focusedWindowMetadata()
                ConversationStore.shared.appendTurn(
                    to: cid,
                    userText: liveGuideGoal,
                    assistantText: result.instruction,
                    appName: meta.appName,
                    windowTitle: meta.title
                )
            }
            liveGuideOverlay?.model.apply(result: result)
            if AppSettings.shared.liveGuideVoiceEnabled {
                let voiceText = result.done
                    ? result.instruction
                    : "Step \(liveGuideStepSummaries.count). " + result.instruction
                liveGuideVoiceListener?.pause()
                liveGuideOverlay?.onSpeechFinished = { [weak self] in
                    self?.liveGuideVoiceListener?.resume()
                }
                liveGuideOverlay?.speakInstruction(voiceText)
            }
            if result.done {
                pipeline.toastMessage = "Live Guide: goal complete! Say \"stop\" or press Esc."
            }
        } catch {
            guard generation == liveGuideGeneration else { return }
            let msg = Self.liveGuideErrorMessage(from: (error as NSError).localizedDescription)
            pipeline.toastMessage = "Live Guide failed: \(msg)"
            liveGuideOverlay?.model.setError(msg)
            stopLiveGuideSession()
        }
    }


    private static func promptLiveGuideGoalAsync() async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            NSApp.activate(ignoringOtherApps: true)
            let session = LiveGuideGoalPromptSession(continuation: continuation)

            let host = NSHostingController(
                rootView: LiveGuideGoalPromptView(
                    onStart: { text in
                        session.finish(withTrimmedGoal: text)
                    },
                    onCancel: {
                        session.finishCancelled()
                    }
                )
            )

            let contentRect = NSRect(x: 0, y: 0, width: 520, height: 290)
            let p = NSPanel(
                contentRect: contentRect,
                styleMask: [.titled, .fullSizeContentView, .closable],
                backing: .buffered,
                defer: false
            )
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isReleasedWhenClosed = false
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.center()
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.standardWindowButton(.closeButton)?.isHidden = true
            p.standardWindowButton(.miniaturizeButton)?.isHidden = true
            p.standardWindowButton(.zoomButton)?.isHidden = true
            p.contentViewController = host
            p.delegate = session
            session.panel = p

            p.makeKeyAndOrderFront(nil)
        }
    }

    /// Gemini API keys from AI Studio are typically `AIza…` after normalization.
    /// This avoids confusing "invalid API key" errors when users accidentally
    /// paste an OpenAI / Anthropic / Groq key into the Gemini slot.
    private static func looksLikeGeminiAPIKey(_ key: String) -> Bool {
        key.hasPrefix("AIza") && key.count >= 20
    }

    /// Provider-agnostic error message for Live Guide failures.

    private static func liveGuideErrorMessage(from providerDescription: String) -> String {
        let l = providerDescription.lowercased()
        let isKeyish =
            l.contains("api key")
            || l.contains("api_key")
            || l.contains("authentication")
            || l.contains("permission_denied")
            || l.contains("rejected")
            || (l.contains("invalid argument") && l.contains("key"))
        if isKeyish {
            return "Your AI provider rejected this request (usually an API key issue). Open Settings → AI Provider, verify your key, click Save, then try Live Guide again."
        }
        return providerDescription
    }

    private func confirmLiveModeIfFirstRun() -> Bool {
        let key = "zap.liveModeAcknowledged.voice"
        if UserDefaults.standard.bool(forKey: key) { return true }

        let alert = NSAlert()
        alert.messageText = "Live turns Zap into a voice assistant for your screen."
        alert.informativeText = """
        While Live is on, Zap continuously listens through your microphone and, every time you finish a sentence, sends a screenshot plus your spoken request to the AI provider you've configured. The AI's reply is read back to you out loud.

        Each turn costs API tokens against your account. Live ends automatically after \(VoiceLiveSession.maxTurns) turns or when you press Stop.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Start Live")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            UserDefaults.standard.set(true, forKey: key)
            return true
        }
        return false
    }

    // MARK: - Placement helpers

    private func placeTopRight(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        let size = panel.frame.size
        var frame = panel.frame
        frame.origin = NSPoint(x: vf.maxX - size.width - 20, y: vf.maxY - size.height - 20)
        panel.setFrame(clampedFrame(frame), display: true)
    }

    private func placeNearCursor(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let cursorScreen = NSScreen.screens.first { $0.frame.contains(mouse) }
        var frame = panel.frame
        frame.origin = NSPoint(
            x: mouse.x - frame.size.width / 2,
            y: mouse.y - frame.size.height - 14
        )
        panel.setFrame(clampedFrame(frame, preferScreen: cursorScreen), display: true)
    }

    private func placeAnchoredToFocusedWindow(_ panel: NSPanel) {
        let anchor = AccessibilityReader.focusedWindowFrame() ?? NSScreen.main?.visibleFrame ?? .zero
        let size = panel.frame.size
        var frame = panel.frame
        let x = anchor.minX + 16
        let y = anchor.minY + max(0, anchor.height - size.height - 16)
        frame.origin = NSPoint(x: x, y: y)
        panel.setFrame(clampedFrame(frame), display: true)
    }

    private func clampedFrame(_ frame: NSRect, preferScreen: NSScreen? = nil) -> NSRect {
        let screens = NSScreen.screens
        let screen: NSScreen? = {
            if let p = preferScreen, screens.contains(where: { $0 === p }) { return p }
            return screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main
        }()
        guard let screen else { return frame }
        let vf = screen.visibleFrame
        var f = frame
        if f.minX < vf.minX { f.origin.x = vf.minX + 8 }
        if f.maxX > vf.maxX { f.origin.x = vf.maxX - f.size.width - 8 }
        if f.minY < vf.minY { f.origin.y = vf.minY + 8 }
        if f.maxY > vf.maxY { f.origin.y = vf.maxY - f.size.height - 8 }
        return f
    }
}

/// Owns the Live Guide goal prompt lifecycle: resumes the `CheckedContinuation`
/// exactly once, then tears the panel down. No `runModal` / `stopModal`.
@MainActor
private final class LiveGuideGoalPromptSession: NSObject, NSWindowDelegate {
    private var continuation: CheckedContinuation<String?, Never>?
    weak var panel: NSPanel?
    private var didEnd = false

    init(continuation: CheckedContinuation<String?, Never>) {
        self.continuation = continuation
        super.init()
    }

    private func resumeOnce(returning value: String?) {
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(returning: value)
    }

    func finishCancelled() {
        finish(returning: nil)
    }

    func finish(withTrimmedGoal text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(returning: trimmed.isEmpty ? nil : trimmed)
    }

    private func finish(returning value: String?) {
        guard !didEnd else { return }
        didEnd = true
        resumeOnce(returning: value)
        let p = panel
        DispatchQueue.main.async {
            p?.delegate = nil
            p?.orderOut(nil)
            p?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !didEnd else { return }
        didEnd = true
        resumeOnce(returning: nil)
    }
}

private struct LiveGuideGoalPromptView: View {
    @State private var goal: String = ""
    @FocusState private var fieldFocused: Bool
    let onStart: (String) -> Void
    let onCancel: () -> Void

    private var trimmedGoal: String {
        goal.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            ZapBackground(compact: true)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 14)

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        ZapTheme.aurora.opacity(0.28),
                                        Color(red: 0.24, green: 0.55, blue: 0.98).opacity(0.22),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(ZapTheme.aurora.opacity(0.55), lineWidth: 1)
                            )
                        Image(systemName: "scope")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(ZapTheme.aurora)
                    }
                    .frame(width: 52, height: 52)
                    .shadow(color: ZapTheme.aurora.opacity(0.35), radius: 14, x: 0, y: 4)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("LIVE GUIDE")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(2.4)
                            .foregroundStyle(ZapTheme.inkFaint)
                        Text("What do you want to do?")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(ZapTheme.ink)
                    }
                    Spacer(minLength: 0)
                }

                Text("Zap watches this screen and highlights the next control to click. Press Return to start, then your Live Guide hotkey advances each step.")
                    .font(.system(size: 13))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("e.g. Export this document as PDF…", text: $goal)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .font(.system(size: 14))
                    .foregroundStyle(ZapTheme.ink)
                    .tint(ZapTheme.amber)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.black.opacity(0.32))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(fieldFocused ? 0.32 : 0.12),
                                lineWidth: 1
                            )
                    )
                    .animation(.easeOut(duration: 0.12), value: fieldFocused)
                    .onSubmit {
                        guard !trimmedGoal.isEmpty else { return }
                        onStart(trimmedGoal)
                    }

                HStack(spacing: 10) {
                    Spacer()
                    Button(action: onCancel) {
                        Text("Cancel")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ZapTheme.inkSoft)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        guard !trimmedGoal.isEmpty else { return }
                        onStart(trimmedGoal)
                    } label: {
                        Text("Start")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(red: 0.04, green: 0.024, blue: 0.071))
                            .padding(.horizontal, 28)
                            .padding(.vertical, 9)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [ZapTheme.amber, ZapTheme.mars],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                            )
                            .shadow(color: ZapTheme.mars.opacity(0.45), radius: 14, x: 0, y: 5)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedGoal.isEmpty)
                    .opacity(trimmedGoal.isEmpty ? 0.55 : 1)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
        }
        .frame(width: 520, height: 290)
        .onExitCommand { onCancel() }
        .onAppear { fieldFocused = true }
    }
}
