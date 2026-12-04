import AppKit

/// Boots the guide engine and the notch. Call `start()` once at launch.
@MainActor
enum GuideModule {
    private static var onboarding: OnboardingWindowController?
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        // Which real app the learner is working in (never Zap itself).
        TargetAppTracker.shared.start()
        MicHandler.shared.requestPermission()
        registerKeys()
        _ = NotchController.shared
    }

    static func showOnboarding() {
        if onboarding == nil { onboarding = OnboardingWindowController() }
        onboarding?.show()
    }

    /// The question Zap asked instead of planning ("Which app?"), so the user's next words answer
    /// it instead of starting a new request.
    static var pendingQuestion: (task: String, question: String, options: [String], asked: Date)?

    /// The reply joined to the request it answers; nil when nothing was asked, it was asked over
    /// 3 minutes ago, or the reply is over 4 words and names none of the options (then the reply is
    /// a new request, e.g. "what does this error mean?"). Either way the question is used up.
    static func answeringPending(_ reply: String, now: Date = Date()) -> String? {
        defer { pendingQuestion = nil }
        guard let p = pendingQuestion, now.timeIntervalSince(p.asked) < 180,
              reply.split(whereSeparator: \.isWhitespace).count <= 4
                || p.options.contains(where: { reply.localizedCaseInsensitiveContains($0) })
        else { return nil }
        return "\(p.task) (Zap asked: \(p.question) The user answered: \(reply))"
    }

    /// Plans a task against the live screen and starts guiding it.
    static func guide(task: String) async {
        let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { return }
        pendingQuestion = nil
        if GuidanceEngine.shared.isRunning { GuidanceEngine.shared.stopGuidance() }
        // Set before planning so the plan call (a task's largest) counts toward the task's cost.
        DebugLogger.runID = String(UUID().uuidString.prefix(8))
        OverlayWindowController.shared.showBanner("Planning: “\(task)”…")
        do {
            // A fresh element list: the cached one can describe an earlier screen and invite made-up labels.
            await AXTreeReader.shared.prewarmTargetElements()
            // Esc during the element read skips the paid plan call; Esc as the plan lands starts no guide.
            try Task.checkCancellation()
            let plan = try await GuideClient.shared.generatePlan(
                task: task, screenContext: ScreenContextBuilder.build(),
                sessionContext: RecentTasks.shared.contextForPlan())
            try Task.checkCancellation()
            OverlayWindowController.shared.hideDot()
            GuidanceEngine.shared.startGuidance(plan: plan)
        } catch _ where Task.isCancelled {
            // The user pressed Esc: no apology or question, just take the planning line away.
            NotchModel.shared.clearStatus()
            DebugLogger.log("PLAN", "plan cancelled")
        } catch let APIError.clarify(prompt, options) {
            // Vague request: ask instead of guessing; the next thing typed or said is the answer.
            pendingQuestion = (task, prompt, options, Date())
            let choices = options.isEmpty ? "" : " (\(options.joined(separator: " / ")))"
            OverlayWindowController.shared.showBanner("One question first: \(prompt)\(choices)", autoDismissAfter: 12)
            NotchModel.shared.showStatus("One question first: \(prompt)\(choices) Type or say your answer.")
            Speaker.shared.speak(options.isEmpty ? prompt : "\(prompt) \(options.joined(separator: ", "))?")
            NotchController.shared.summon()
        } catch {
            OverlayWindowController.shared.showBanner("I couldn't plan that: \(error.localizedDescription)", autoDismissAfter: 10)
            Speaker.shared.speak("Sorry, I couldn't plan that.")
            DebugLogger.log("PLAN", "plan failed: \(error.localizedDescription)")
        }
        // No guide started (a question or an error): later calls must not join this run.
        if !GuidanceEngine.shared.isRunning { DebugLogger.runID = "" }
    }

    /// Keys the event tap owns: Esc cancels planning or stops a guide, holding right ⌘ (or ⌃⌥⌘V) talks,
    /// ⌃⌥⌘N confirms "that click was right" or looks again for the target.
    private static func registerKeys() {
        let keys = KeyEventTap.shared
        keys.escStopAction = {
            MainActor.assumeIsolated {
                if NotchModel.shared.planning {
                    NotchModel.shared.cancelPlanning()
                    return true
                }
                guard GuidanceEngine.shared.isRunning else { return false }
                GuidanceEngine.shared.stopGuidance()
                Speaker.shared.speak("Stopped.")
                return true
            }
        }
        keys.registerHold(keyCode: 9, name: "voice",
            onPress: { Task { @MainActor in VoiceCommandEngine.shared.beginPushToTalk() } },
            onRelease: { Task { @MainActor in VoiceCommandEngine.shared.endPushToTalk() } })
        keys.registerRightCommandHold(
            onStart: { Task { @MainActor in VoiceCommandEngine.shared.beginPushToTalk() } },
            onSubmit: { Task { @MainActor in VoiceCommandEngine.shared.endPushToTalk() } },
            onCancel: { Task { @MainActor in VoiceCommandEngine.shared.cancelPushToTalk() } })
        keys.register(keyCode: 45, name: "re-detect") {
            Task { @MainActor in GuidanceEngine.shared.debugRelocate() }
        }
        keys.start()
    }
}
