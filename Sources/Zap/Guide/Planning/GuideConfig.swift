import Foundation

/// Tuning for the guide engine.
enum GuideConfig {
    /// Gemini reasons about the exact element before pointing: fewer misses, more tokens.
    static var maxAccuracy: Bool { true }

    /// Below this self-reported Gemini confidence the guide describes the target instead of pointing.
    static let visionMinConfidence = 0.55
}
