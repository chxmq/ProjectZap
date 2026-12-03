import AppKit

/// Boots the guide engine inside Zap: what Waylo's own AppDelegate did, minus its menu-bar
/// item (Zap has one) and the backend sync. Call `start()` once at launch.
@MainActor
enum WayloModule {
    private static var notchPanel: NotchPanelController?
    private static var onboarding: OnboardingWindowController?
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        WayloConfig.registerDefaults()
        // Which real app the learner is working in (never Zap itself).
        TargetAppTracker.shared.start()
        Task.detached(priority: .utility) { await IconMemory.shared.syncFromBackend() }
        MicHandler.shared.requestPermission()
        registerHotkeys()
    }

    /// The guide panel in the notch, open and ready for a task.
    static func showGuide() {
        if notchPanel == nil { notchPanel = NotchPanelController() }
        if !AXIsProcessTrusted() || !ScreenRecordingPermission.isGranted { showOnboarding() }
        notchPanel?.expand()
    }

    /// Plans a task against the live screen and starts guiding it (the HUD, Chatbox and Voice Live use this).
    static func guide(task: String) async {
        let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { return }
        if GuidanceEngine.shared.isRunning { GuidanceEngine.shared.stopGuidance() }
        showPanel()
        OverlayWindowController.shared.showBanner("Planning: “\(task)”…")
        do {
            let plan = try await WayloAPIClient.shared.generatePlan(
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

    private static func registerHotkeys() {
        let hk = WayloHotkeyManager.shared
        // Esc stops a running guide; it is only consumed when something was running.
        hk.escStopAction = {
            MainActor.assumeIsolated {
                if AgentEngine.shared.isRunning {
                    AgentEngine.shared.stop()
                    Speaker.shared.stop()
                    OverlayWindowController.shared.hideDot()
                    return true
                }
                if GuidanceEngine.shared.isRunning {
                    GuidanceEngine.shared.stopGuidance()
                    Speaker.shared.speak("Stopped.")
                    return true
                }
                return false
            }
        }
        // Hold Right ⌘ (or ⌃⌥⌘V) and speak a task, or a correction mid-guide.
        hk.registerHold(keyCode: 9, name: "voice",
            onPress: { Task { @MainActor in VoiceCommandEngine.shared.beginPushToTalk() } },
            onRelease: { Task { @MainActor in VoiceCommandEngine.shared.endPushToTalk() } })
        hk.registerModifierHold(keyCode: WayloHotkeyManager.rightCommandKeyCode, name: "voice",
            onPress: { Task { @MainActor in VoiceCommandEngine.shared.beginPushToTalk() } },
            onRelease: { Task { @MainActor in VoiceCommandEngine.shared.endPushToTalk() } })
        // ⌃⌥⌘N: "that click was right, continue" — or look again for the target.
        hk.register(keyCode: 45, name: "re-detect") {
            Task { @MainActor in GuidanceEngine.shared.debugRelocate() }
        }
        // ⌃⌥⌘A: hold to ask a question by voice. ⌃⌥⌘Q: ask about what is on screen.
        hk.registerHold(keyCode: 0, name: "ask",
            onPress: { Task { @MainActor in ConversationEngine.shared.beginPushToTalk() } },
            onRelease: { Task { @MainActor in ConversationEngine.shared.endPushToTalk() } })
        hk.register(keyCode: 12, name: "screen-question") {
            Task { @MainActor in ConversationEngine.shared.askAboutScreen() }
        }
        // ⌃⌥⌘W: show or hide the guide panel.
        hk.register(keyCode: 13, name: "panel") {
            Task { @MainActor in togglePanel() }
        }
        // ⌃⌥⌘D: debug overlay. ⌃⌥⌘T: coordinate self-test.
        hk.register(keyCode: 2, name: "debug") {
            Task { @MainActor in
                DebugLogger.isEnabled = true
                DebugOverlayController.shared.toggle()
            }
        }
        hk.register(keyCode: 17, name: "coord-test") {
            Task { @MainActor in CoordinateTester.runCoordinateTest() }
        }
        hk.start()
    }
}
