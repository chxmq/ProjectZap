import Foundation

/// What comes with the ring on screen, set in Settings → Overlay.
enum OverlayPreferences {
    static let speakKey = "zap.study.speak"
    static let captionsKey = "zap.overlay.captions"
    static let fadingKey = "zap.guide.fading"

    static var speak: Bool { flag(speakKey) }
    static var captions: Bool { flag(captionsKey) }
    static var fading: Bool { flag(fadingKey) }

    /// All three are on until the learner turns one off.
    private static func flag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
