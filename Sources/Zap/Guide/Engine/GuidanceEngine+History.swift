import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

/// The run log and events History keeps, and what a finished run leaves remembered.
extension GuidanceEngine {
    // MARK: - Handing the run to History

    /// Counts the run toward backing off, and hands it to History (NotchModel).
    func reportFinished() {
        guard !taskName.isEmpty, !steps.isEmpty else { return }
        LearnerProgress.recordCompletion(of: taskName)
        var info = historyInfo
        info["fade"] = fade.rawValue
        info["helped"] = fade != .tryFirst || helpShown
        NotificationCenter.default.post(name: .zapGuideFinished, object: nil, userInfo: info)
    }

    /// What History keeps of this run: the task, its steps, what was done at each, and how it ended.
    var historyInfo: [String: Any] {
        ["task": taskName, "app": planAppName.isEmpty ? TargetAppTracker.shared.targetName : planAppName,
         "steps": steps.map(\.instruction), "log": runLog, "outcome": runOutcome]
    }

    // MARK: - Remembering a finished plan

    /// A finished guide is remembered on this Mac: its plan, so a repeat needs no AI call,
    /// and the labels the learner's own clicks confirmed.
    func rememberPlan() {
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

    // MARK: - Events and eval harvest

    /// When the guide moves past the shown step, logs how it went; when a different step comes up,
    /// starts its counts afresh (a re-locate of the same step keeps them, so caps hold).
    func noteStepOutcome(advancingTo index: Int) {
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
    func endRun(_ outcome: String) {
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
    func harvestGround(step: Step, box: CGRect?, point: CGPoint?, source: String) {
        guard EvalHarvest.isOn, let capture = lastStepCapture else { return }
        EvalHarvest.saveGround(capture: capture, label: step.targetLabel, instruction: step.instruction,
                               description: step.elementDescription, targetType: step.targetType.rawValue,
                               app: TargetAppTracker.shared.targetName, axBox: box, axPoint: point, source: source)
    }
}
