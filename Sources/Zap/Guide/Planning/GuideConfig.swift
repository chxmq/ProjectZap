import Foundation

/// Tuning for the guide engine.
enum GuideConfig {
    /// Below this self-reported Gemini confidence the guide describes the target instead of pointing.
    static let visionMinConfidence = 0.55

    // Guardrails: a stuck step must not turn into an unbounded run of paid screenshot calls.
    /// Model calls one guided task may make (ground, recover, pick, checks). Plans are not counted.
    static let maxModelCallsPerTask = 20
    /// Recovery attempts on one step before Zap hands over to the user.
    static let maxRecoveriesPerStep = 2
    /// Longest plan and replan kept; the prompts ask for these limits, the parser enforces them.
    static let maxPlanSteps = 15
    static let maxReplanSteps = 8
    /// Seconds a step's box may show before its every-2.5 s screenshot checks stop (the AX checks go on).
    static let screenCheckWindow: TimeInterval = 120

    /// Apps whose screen never goes to a cloud model (matched as lowercase substrings of the
    /// bundle ID, since vendors change IDs between versions). A local model still works.
    static let cloudDenylist = ["1password", "onepassword", "bitwarden", "lastpass", "dashlane",
                                "keepassxc", "enpass", "com.apple.keychainaccess", "com.apple.passwords"]

    static func blocksCloud(bundleID: String, onDevice: Bool) -> Bool {
        let id = bundleID.lowercased()
        return !onDevice && !id.isEmpty && cloudDenylist.contains { id.contains($0) }
    }
}
