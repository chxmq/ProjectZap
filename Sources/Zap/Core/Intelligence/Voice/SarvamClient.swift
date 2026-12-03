import Foundation

// MARK: - Language catalog (parity with Windows `sarvamService.ts`)

enum SarvamLanguageCatalog {
    /// (code, picker label)
    static let languageOptions: [(code: String, label: String)] = [
        ("en-IN", "English"),
        ("hi-IN", "Hindi"),
        ("bn-IN", "Bengali"),
        ("gu-IN", "Gujarati"),
        ("kn-IN", "Kannada"),
        ("ml-IN", "Malayalam"),
        ("mr-IN", "Marathi"),
        ("od-IN", "Odia"),
        ("pa-IN", "Punjabi"),
        ("ta-IN", "Tamil"),
        ("te-IN", "Telugu"),
        ("as-IN", "Assamese"),
        ("ur-IN", "Urdu"),
        ("ne-IN", "Nepali"),
        ("kok-IN", "Konkani"),
        ("sa-IN", "Sanskrit"),
    ]

    private static let promptNames: [String: String] = [
        "en-IN": "English",
        "hi-IN": "Hindi (हिन्दी)",
        "bn-IN": "Bengali (বাংলা)",
        "gu-IN": "Gujarati (ગુજરાતી)",
        "kn-IN": "Kannada (ಕನ್ನಡ)",
        "ml-IN": "Malayalam (മലയാളം)",
        "mr-IN": "Marathi (मराठी)",
        "od-IN": "Odia (ଓଡ଼ିଆ)",
        "pa-IN": "Punjabi (ਪੰਜਾਬੀ)",
        "ta-IN": "Tamil (தமிழ்)",
        "te-IN": "Telugu (తెలుగు)",
        "as-IN": "Assamese (অসমীয়া)",
        "ur-IN": "Urdu (اردو)",
        "ne-IN": "Nepali (नेपाली)",
        "kok-IN": "Konkani (कोंकणी)",
        "sa-IN": "Sanskrit (संस्कृतम्)",
    ]

    /// Appends to system prompts so the model answers in the chosen locale.
    static func languageInstructionSuffix(for code: String?) -> String {
        let trimmed = code?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effective = trimmed.isEmpty ? "en-IN" : trimmed
        guard effective != "en-IN", effective != "unknown" else { return "" }
        let langName = promptNames[effective] ?? effective
        return """

        IMPORTANT: You MUST respond entirely in \(langName). Write all your answers, labels, steps, and explanations in \(langName) only. Do not use English unless specifically asked.
        """
    }

    static let ttsSpeakers: [(id: String, label: String)] = [
        ("meera", "Meera"),
        ("pavithra", "Pavithra"),
        ("maitreyi", "Maitreyi"),
        ("arvind", "Arvind"),
        ("amol", "Amol"),
        ("amartya", "Amartya"),
        ("diya", "Diya"),
        ("neel", "Neel"),
        ("misha", "Misha"),
        ("vian", "Vian"),
        ("arjun", "Arjun"),
        ("maya", "Maya"),
    ]

    static let defaultTTSSpeaker = "meera"
}

// MARK: - Sarvam REST (STT)

enum SarvamClient {
    private static let sttURL = URL(string: "https://api.sarvam.ai/speech-to-text")!

    /// Multipart upload of a local audio file (WAV from `AudioRecorder`).
    static func transcribe(audioFileURL: URL, apiKey: String, languageCode: String) async throws -> (text: String, detectedLanguage: String?) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw NSError(domain: "Zap", code: 91, userInfo: [NSLocalizedDescriptionKey: "Sarvam API key is empty"])
        }

        let fileData = try Data(contentsOf: audioFileURL)
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()

        func append(_ s: String) {
            if let d = s.data(using: .utf8) { body.append(d) }
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n")
        append("Content-Type: audio/wav\r\n\r\n")
        body.append(fileData)
        append("\r\n")

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"model\"\r\n\r\n")
        append("saarika:v2.5\r\n")

        let lang = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lang.isEmpty, lang != "unknown" {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"language_code\"\r\n\r\n")
            append("\(lang)\r\n")
        }

        append("--\(boundary)--\r\n")

        var request = URLRequest(url: Self.sttURL)
        request.httpMethod = "POST"
        request.setValue(trimmedKey, forHTTPHeaderField: "api-subscription-key")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "Zap", code: 92, userInfo: [NSLocalizedDescriptionKey: "Invalid Sarvam response"])
        }
        guard (200 ... 299).contains(http.statusCode) else {
            let snippet = String(String(data: data, encoding: .utf8) ?? "").prefix(400)
            throw NSError(domain: "Zap", code: 93, userInfo: [NSLocalizedDescriptionKey: "Sarvam STT error \(http.statusCode): \(snippet)"])
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Zap", code: 94, userInfo: [NSLocalizedDescriptionKey: "Sarvam STT: invalid JSON"])
        }
        let text = (json["transcript"] as? String) ?? ""
        let detected = json["language_code"] as? String
        return (text, detected)
    }
}
