import AVFoundation

/// Reads guide steps aloud: Kokoro for English when the learner picked it in Settings → Overlay,
/// otherwise the best installed Apple voice for the learner's language.
/// "Speak answers and steps aloud" in Settings → Overlay turns it off.
@MainActor
final class Speaker {
    static let shared = Speaker()

    private let synthesizer = AVSpeechSynthesizer()

    private init() {}

    func speak(_ text: String) {
        speak(text, language: LanguagePreference.current.voice?.language ?? "en-US")
    }

    /// `language` picks the Apple voice. A new line cuts off the one before it.
    func speak(_ text: String, language: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, OverlayPreferences.speak else { return }
        stop()
        let kokoro = KokoroVoice.shared
        let chosen = OverlayPreferences.useKokoro()
        if chosen, kokoro.status == .idle { kokoro.prepare() } // speech was off at launch
        if Self.usesKokoro(trimmed, language: language, chosen: chosen, ready: kokoro.status == .ready) {
            kokoro.speak(trimmed) { [weak self] in self?.apple(trimmed, language: language) }
        } else {
            apple(trimmed, language: language)
        }
    }

    /// Kokoro reads English only, and only once its model is loaded; everything else gets the Apple voice.
    nonisolated static func usesKokoro(_ text: String, language: String, chosen: Bool, ready: Bool) -> Bool {
        chosen && ready && language.hasPrefix("en") && AnswerSession.speechLanguage(for: text).hasPrefix("en")
    }

    private func apple(_ text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice(forLanguage: language) ?? AVSpeechSynthesisVoice(language: language)
        utterance.rate = 0.48
        synthesizer.speak(utterance)
    }

    func stop() {
        KokoroVoice.shared.stop()
        synthesizer.stopSpeaking(at: .immediate)
    }

    private static var voiceCache: [String: AVSpeechSynthesisVoice] = [:]
    static func bestVoice(forLanguage language: String) -> AVSpeechSynthesisVoice? {
        let lang = language.lowercased()
        if let cached = voiceCache[lang] { return cached }
        let prefix = String(lang.prefix(2))
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(prefix)
        }
        func score(_ v: AVSpeechSynthesisVoice) -> Int {
            var s = 0
            switch v.quality {
            case .premium:  s += 300
            case .enhanced: s += 200
            default:        s += 0
            }
            if v.language.lowercased() == lang { s += 20 }
            if v.identifier.lowercased().contains("siri") { s += 50 }
            if v.identifier.lowercased().contains("eloquence") { s -= 100 }
            if v.identifier.contains("speech.synthesis.voice") { s -= 100 } // novelty set
            return s
        }
        let best = candidates.max { score($0) < score($1) }
        if let best { voiceCache[lang] = best }
        return best
    }
}
