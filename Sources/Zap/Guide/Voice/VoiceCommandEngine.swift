import Foundation
import AppKit

/// Push-to-talk: hold the right ⌘ key (or ⌃⌥⌘V) and speak a question or a task (registered in GuideModule via KeyEventTap).
///
/// - If no guide is running, a question goes to the notch answer and anything
///   else is treated as a new task: a plan is generated and the guide starts.
/// - If a guide IS running, the phrase is treated as a correction
///   (e.g. "that's the wrong button, this icon doesn't exist here"). It is sent
///   to the recovery model with a fresh screenshot so the guide can relabel the
///   step, replan the rest, and continue from there.
@MainActor
final class VoiceCommandEngine {
    static let shared = VoiceCommandEngine()

    enum VState { case idle, listening, working }
    private var state: VState = .idle

    private init() {}

    /// Hold-to-talk START (right ⌘ held alone, or ⌃⌥⌘V): capture until release.
    func beginPushToTalk() {
        guard state == .idle else { return }
        state = .listening
        OverlayWindowController.shared.showBanner("Listening…")
        DebugLogger.log("VOICE", "push-to-talk begin (guideRunning=\(GuidanceEngine.shared.isRunning))")
        MicHandler.shared.listen(hold: true) { [weak self] outcome in
            Task { await self?.handle(outcome) }
        }
    }

    /// Hold-to-talk END (released): finalize and process the transcript.
    func endPushToTalk() {
        guard state == .listening else { return }
        OverlayWindowController.shared.showBanner("Got it", autoDismissAfter: 4)
        MicHandler.shared.stop()
    }

    /// A key or click during the hold: it was a shortcut, so drop the capture without a word.
    func cancelPushToTalk() {
        guard state == .listening else { return }
        MicHandler.shared.cancel()
    }

    private func handle(_ outcome: MicHandler.Outcome) async {
        guard state == .listening else { return }
        guard case .heard(let text) = outcome else {
            state = .idle
            var pause: UInt64 = 0
            if case .failed(let why) = outcome {
                OverlayWindowController.shared.showBanner(why, autoDismissAfter: 5)
                pause = 2_000_000_000   // let the line be read before the step comes back
            } else {
                OverlayWindowController.shared.hideDot()
            }
            guard GuidanceEngine.shared.isRunning else { return }
            try? await Task.sleep(nanoseconds: pause)
            // The banner covered the guide's step: bring it back, unless a new hold began meanwhile.
            if state == .idle { GuidanceEngine.shared.relocate() }
            return
        }

        state = .working
        DebugLogger.log("VOICE", "heard: '\(text)'")

        if GuidanceEngine.shared.isRunning {
            // Mid-guide: spoken correction / follow-up → recover & continue.
            OverlayWindowController.shared.showBanner("“\(text)”")
            GuidanceEngine.shared.applyVoiceCorrection(text)
            state = .idle
        } else if RequestKind.classify(text) == .ask {
            // A question about the screen: answered and ringed in the notch.
            OverlayWindowController.shared.hideDot()
            NotchModel.shared.open()
            await NotchModel.shared.submit(text)
            state = .idle
        } else {
            // No guide: start a new task from the spoken phrase.
            await startNewTask(text)
        }
    }

    private func startNewTask(_ task: String) async {
        // Direct intents (open a site, web search, launch an app) execute
        // instantly — no plan, no dot, no cost.
        if let intent = IntentShortcuts.match(task) {
            let spoken = IntentShortcuts.perform(intent)
            OverlayWindowController.shared.showBanner(spoken, autoDismissAfter: 5)
            Speaker.shared.speak(spoken)
            state = .idle
            return
        }

        OverlayWindowController.shared.showBanner("Planning: “\(task)”…")
        Speaker.shared.speak("Okay, let me figure that out.")
        do {
            let context = ScreenContextBuilder.build()
            DebugLogger.log("PLAN", "screenContext \(context.count) chars")
            let plan = try await GuideClient.shared.generatePlan(
                task: task, screenContext: context,
                sessionContext: RecentTasks.shared.contextForPlan())
            OverlayWindowController.shared.hideDot()
            GuidanceEngine.shared.startGuidance(plan: plan)
            DebugLogger.log("VOICE", "started guide for '\(task)' (\(plan.steps.count) steps)")
        } catch {
            if case let APIError.serverMessage(detail) = error {
                OverlayWindowController.shared.showBanner("I couldn't plan that: \(detail)", autoDismissAfter: 10)
            } else {
                OverlayWindowController.shared.showBanner("I couldn't plan that. Hold the right ⌘ key and try again.", autoDismissAfter: 8)
            }
            Speaker.shared.speak("Sorry, I couldn't plan that. Please try again.")
            DebugLogger.log("VOICE", "plan failed: \(error.localizedDescription)")
        }
        state = .idle
    }
}
