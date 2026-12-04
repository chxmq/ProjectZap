import Foundation
import Speech

/// The user's saved spoken-language preference (English by default). Drives
/// speech recognition (MicHandler), TTS (Speaker) and the guide's own phrases (L10n).
enum LanguagePreference: String {
    case english = "en-US"
    case hindi = "hi-IN"
    case punjabi = "pa-IN"

    /// Written by the Language picker in Settings → Overlay.
    /// "waylo" is the app's old name; kept so users' saved choice survives (renaming would reset it).
    static let defaultsKey = "waylo.speechLanguage"

    static var current: LanguagePreference {
        LanguagePreference(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .english
    }

    /// A recognizer for this language, falling back to en-US when the OS has
    /// no model for it (Apple's STT coverage varies — Punjabi in particular
    /// may be unavailable; the fallback keeps voice input working).
    /// SFSpeechRecognizer(locale:) returns nil for unsupported locales;
    /// isAvailable can be transiently false (network), so nil is the only
    /// signal we act on here.
    var recognizer: SFSpeechRecognizer? {
        if let r = SFSpeechRecognizer(locale: Locale(identifier: rawValue)) {
            return r
        }
        DebugLogger.log("LANG", "no STT for \(rawValue) — falling back to en-US")
        return SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }
}
