import AppKit

/// Boots the guide engine and owns the notch panel. Call `start()` once at launch.
@MainActor
enum GuideModule {
    private static var notchPanel: NotchPanelController?
    private static var onboarding: OnboardingWindowController?
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        // Which real app the learner is working in (never Zap itself).
        TargetAppTracker.shared.start()
        Task.detached(priority: .utility) { await IconMemory.shared.syncFromBackend() }
        MicHandler.shared.requestPermission()
        registerKeys()
    }

    /// The notch panel, open and ready for a request.
    static func showGuide() {
        if notchPanel == nil { notchPanel = NotchPanelController() }
        notchPanel?.expand()
    }

    static func togglePanel() {
        if notchPanel == nil { notchPanel = NotchPanelController() }
        notchPanel?.toggle()
    }

    static func showPanel() {
        if notchPanel == nil { notchPanel = NotchPanelController() }
        notchPanel?.show()
    }

    static func showOnboarding() {
        if onboarding == nil { onboarding = OnboardingWindowController() }
        onboarding?.show()
    }

    /// Plans a task against the live screen and starts guiding it.
    static func guide(task: String) async {
        let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { return }
        if GuidanceEngine.shared.isRunning { GuidanceEngine.shared.stopGuidance() }
        showPanel()
        OverlayWindowController.shared.showBanner("Planning: “\(task)”…")
        do {
            let plan = try await GuideClient.shared.generatePlan(
                task: task, screenContext: ScreenContextBuilder.build(),
                sessionContext: SkillSession.shared.contextForPlan())
            OverlayWindowController.shared.hideDot()
            GuidanceEngine.shared.startGuidance(plan: plan)
        } catch let APIError.clarify(prompt, options) {
            let choices = options.isEmpty ? "" : " (\(options.joined(separator: " / ")))"
            OverlayWindowController.shared.showBanner("One question first: \(prompt)\(choices)", autoDismissAfter: 12)
            Speaker.shared.speak(prompt)
            showGuide()
        } catch {
            OverlayWindowController.shared.showBanner("I couldn't plan that: \(error.localizedDescription)", autoDismissAfter: 10)
            Speaker.shared.speak("Sorry, I couldn't plan that.")
        }
    }

    /// Keys the event tap owns: Esc stops a guide, holding right ⌘ (or ⌃⌥⌘V) talks,
    /// ⌃⌥⌘N confirms "that click was right" or looks again for the target.
    private static func registerKeys() {
        let keys = KeyEventTap.shared
        keys.escStopAction = {
            MainActor.assumeIsolated {
                guard GuidanceEngine.shared.isRunning else { return false }
                GuidanceEngine.shared.stopGuidance()
                Speaker.shared.speak("Stopped.")
                return true
            }
        }
        keys.registerHold(keyCode: 9, name: "voice",
            onPress: { Task { @MainActor in VoiceCommandEngine.shared.beginPushToTalk() } },
            onRelease: { Task { @MainActor in VoiceCommandEngine.shared.endPushToTalk() } })
        keys.registerModifierHold(keyCode: KeyEventTap.rightCommandKeyCode, name: "voice",
            onPress: { Task { @MainActor in VoiceCommandEngine.shared.beginPushToTalk() } },
            onRelease: { Task { @MainActor in VoiceCommandEngine.shared.endPushToTalk() } })
        keys.register(keyCode: 45, name: "re-detect") {
            Task { @MainActor in GuidanceEngine.shared.debugRelocate() }
        }
        keys.start()
    }
}
