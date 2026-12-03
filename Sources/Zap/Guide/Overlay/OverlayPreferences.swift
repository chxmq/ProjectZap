import Foundation

/// What comes with the ring on screen, set in Settings → Overlay.
enum OverlayPreferences {
    static let speakKey = "zap.study.speak"
    static let captionsKey = "zap.overlay.captions"
    static let fadingKey = "zap.guide.fading"

    /// "apple" or "kokoro"; the Apple voice until the learner picks Kokoro.
    static let voiceKey = "zap.voice.engine"
    static let kokoroVoiceKey = "zap.voice.kokoro"

    static var speak: Bool { flag(speakKey) }
    static var captions: Bool { flag(captionsKey) }
    static var fading: Bool { flag(fadingKey) }

    static func useKokoro(defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: voiceKey) == "kokoro"
    }

    static func kokoroVoice(defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: kokoroVoiceKey) ?? "af_heart"
    }

    /// All three are on until the learner turns one off.
    private static func flag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
