import Foundation

/// Tuning for the guide engine.
enum GuideConfig {
    /// Below this self-reported Gemini confidence the guide describes the target instead of pointing.
    static let visionMinConfidence = 0.55
}
