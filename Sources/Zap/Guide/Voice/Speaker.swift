import AVFoundation

/// Reads guide steps aloud with the best installed voice for the learner's language.
/// "Speak answers and steps aloud" in Settings → Overlay turns it off.
final class Speaker: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    static let shared = Speaker()

    private let synthesizer = AVSpeechSynthesizer()

    override private init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, OverlayPreferences.speak else { return }
        stop()
        let language = (LanguagePreference.current.voice?.language) ?? "en-US"
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = Self.bestVoice(forLanguage: language) ?? AVSpeechSynthesisVoice(language: language)
        utterance.rate = 0.48
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    var isSpeaking: Bool { synthesizer.isSpeaking }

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
