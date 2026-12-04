import Foundation

/// How much help a step gets. Guidance backs off as a task is learned: full narration and
/// the box at first, a short cue later, and finally the learner tries before anything shows.
enum GuideFade: String, Equatable {
    case full, short, tryFirst
}

/// Completed runs per task, kept on this Mac. Thresholds follow Guido's Familiarity:
/// runs 1-2 full, 3-4 short, 5 and later try first.
enum LearnerProgress {
    private static let key = "zap.guide.completions"
    /// How long a try-first step waits before pointing.
    static let tryFirstDelay: TimeInterval = 5

    static func completions(of task: String, defaults: UserDefaults = .standard) -> Int {
        (defaults.dictionary(forKey: key)?[GuideMemory.taskKey(task)] as? Int) ?? 0
    }

    static func recordCompletion(of task: String, defaults: UserDefaults = .standard) {
        let k = GuideMemory.taskKey(task)
        guard !k.isEmpty else { return }
        var all = defaults.dictionary(forKey: key) ?? [:]
        all[k] = ((all[k] as? Int) ?? 0) + 1
        defaults.set(all, forKey: key)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    static func fade(afterCompletions n: Int, enabled: Bool = OverlayPreferences.fading) -> GuideFade {
        guard enabled else { return .full }
        return n <= 1 ? .full : n <= 3 ? .short : .tryFirst
    }

    /// The first clause of an instruction, at most about 40 characters, cut at a word.
    static func short(_ instruction: String) -> String {
        let clause = instruction.split(whereSeparator: { ".,;:—".contains($0) }).first.map(String.init) ?? instruction
        let text = clause.trimmingCharacters(in: .whitespaces)
        guard text.count > 40 else { return text }
        let cut = text.prefix(40)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }
}

extension Notification.Name {
    /// Posted when a guide finishes. userInfo: task, app, steps ([String]), fade (GuideFade raw), helped (Bool).
    static let zapGuideFinished = Notification.Name("zap.guideFinished")
    /// Posted when a guide starts, so History shows it even if it is stopped. userInfo: task, app, steps.
    static let zapGuideStarted = Notification.Name("zap.guideStarted")
    /// Posted when a running guide is stopped, so History keeps how far it got.
    static let zapGuideStopped = Notification.Name("zap.guideStopped")
}
