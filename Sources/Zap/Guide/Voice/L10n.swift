import Foundation

/// Lightweight localization for the guide's own status lines and spoken
/// phrases, keyed off the user's LanguagePreference — the same switch that
/// drives STT/TTS.
///
/// Missing keys fall back to English, so partially-translated languages
/// degrade gracefully instead of showing raw keys.
enum L10n {

    static func t(_ key: String) -> String {
        let table: [String: String]
        switch LanguagePreference.current {
        case .english: table = en
        case .hindi: table = hi
        case .punjabi: table = pa
        }
        return table[key] ?? en[key] ?? key
    }

    /// "Step 2 of 5" in the current language.
    static func step(_ index: Int, _ total: Int) -> String {
        String(format: t("step_of"), index, total)
    }

    private static let en: [String: String] = [
        "step_of": "Step %d of %d",
        "click_highlight": " — click the highlighted spot to continue",
        "risky_caution": "Careful: this may not be undoable. Double-check before you click.",
        "finding": "Finding it on screen...",
        "manual_fallback": "I couldn't find it. Do it yourself, then press Next.",
        "spoken_done": "All done! You've completed the task.",
        "spoken_not_found": "I couldn't find that one. Please do it yourself, then press Next.",
        "spoken_going_back": "Going back.",
        "spoken_skipping": "Skipping ahead.",
        "spoken_again": "Here it is again.",
    ]

    private static let hi: [String: String] = [
        "step_of": "चरण %d / %d",
        "click_highlight": " — आगे बढ़ने के लिए हाइलाइट की गई जगह पर क्लिक करें",
        "risky_caution": "सावधान: यह शायद वापस न हो सके। क्लिक करने से पहले दोबारा जाँच लें।",
        "finding": "स्क्रीन पर ढूँढ रहा हूँ...",
        "manual_fallback": "मुझे यह नहीं मिला। आप खुद कर लें, फिर 'आगे' दबाएँ।",
        "spoken_done": "बहुत बढ़िया! आपने काम पूरा कर लिया।",
        "spoken_not_found": "मुझे वह नहीं मिला। आप खुद कर लें, फिर आगे दबाएँ।",
        "spoken_going_back": "पीछे जा रहे हैं।",
        "spoken_skipping": "आगे बढ़ रहे हैं।",
        "spoken_again": "यह रहा, फिर से।",
    ]

    private static let pa: [String: String] = [
        "step_of": "ਕਦਮ %d / %d",
        "click_highlight": " — ਅੱਗੇ ਵਧਣ ਲਈ ਹਾਈਲਾਈਟ ਕੀਤੀ ਥਾਂ 'ਤੇ ਕਲਿੱਕ ਕਰੋ",
        "risky_caution": "ਸਾਵਧਾਨ: ਇਹ ਸ਼ਾਇਦ ਵਾਪਸ ਨਾ ਹੋ ਸਕੇ। ਕਲਿੱਕ ਕਰਨ ਤੋਂ ਪਹਿਲਾਂ ਦੁਬਾਰਾ ਜਾਂਚ ਲਓ।",
        "finding": "ਸਕ੍ਰੀਨ 'ਤੇ ਲੱਭ ਰਿਹਾ ਹਾਂ...",
        "manual_fallback": "ਮੈਨੂੰ ਇਹ ਨਹੀਂ ਮਿਲਿਆ। ਤੁਸੀਂ ਆਪ ਕਰ ਲਵੋ, ਫਿਰ 'ਅੱਗੇ' ਦਬਾਓ।",
        "spoken_done": "ਬਹੁਤ ਵਧੀਆ! ਤੁਸੀਂ ਕੰਮ ਪੂਰਾ ਕਰ ਲਿਆ।",
        "spoken_not_found": "ਮੈਨੂੰ ਉਹ ਨਹੀਂ ਮਿਲਿਆ। ਤੁਸੀਂ ਆਪ ਕਰ ਲਵੋ, ਫਿਰ ਅੱਗੇ ਦਬਾਓ।",
        "spoken_going_back": "ਪਿੱਛੇ ਜਾ ਰਹੇ ਹਾਂ।",
        "spoken_skipping": "ਅੱਗੇ ਵਧ ਰਹੇ ਹਾਂ।",
        "spoken_again": "ਇਹ ਰਿਹਾ, ਫਿਰ ਤੋਂ।",
    ]
}
