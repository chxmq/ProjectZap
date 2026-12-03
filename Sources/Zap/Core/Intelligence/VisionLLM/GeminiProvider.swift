import AppKit
import Foundation

struct GeminiProvider: LLMProvider {
    func summarizeContext(_ input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await call(
            system: LLMPrompts.contextSystemAppendingResponseLanguage(input),
            prompt: LLMPrompts.context(input),
            images: input.images,
            settings: settings
        )
    }

    func answerQuestion(question: String, input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await call(
            system: LLMPrompts.askSystemAppendingResponseLanguage(input),
            prompt: LLMPrompts.answer(question: question, input: input),
            images: input.images,
            settings: settings
        )
    }

    private func call(system: String, prompt: String, images: [NSImage], settings: AppSettingsSnapshot) async throws -> String {
        guard let rawKey = settings.apiKey, !rawKey.isEmpty else {
            throw NSError(domain: "Zap", code: 54, userInfo: [NSLocalizedDescriptionKey: "Add an API key in Zap Settings"])
        }
        let key = AppSettings.normalizeSingleLineSecret(rawKey)
        guard !key.isEmpty else {
            throw NSError(domain: "Zap", code: 54, userInfo: [NSLocalizedDescriptionKey: "Add an API key in Zap Settings"])
        }

        var parts: [[String: Any]] = []
        let finalPrompt = "\(system)\n\n\(prompt)"
        parts.append(["text": finalPrompt])

        let dim = CGFloat(settings.maxImageDimension)
        for img in images.prefix(3) {
            guard let data = await LLMImageEncoding.jpegData(from: img, maxDimension: dim) else { continue }
            let b64 = data.base64EncodedString()
            parts.append([
                "inlineData": [
                    "mimeType": "image/jpeg",
                    "data": b64
                ]
            ])
        }

        let body: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": parts
                ]
            ],
            "generationConfig": [
                "temperature": 0.2,
                "maxOutputTokens": 2048
            ]
        ]

        // Use header-based auth so the API key never lands in proxy logs / referers / crash dumps.
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(settings.llmModel):generateContent")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.addValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 60

        // Auto-retry once on 5xx / transport blips. Gemini's free tier
        // semi-regularly returns 503 "model is overloaded" under load.
        // Capture `req` immutably to satisfy Swift 6 sendable checks.
        let request = req
        let (data, resp) = try await LLMRetry.perform {
            try await URLSession.shared.data(for: request)
        }
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "Zap", code: 55, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let msg = LLMErrorParsing.friendlyMessage(from: data, status: http.statusCode)
            throw NSError(domain: "Gemini", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let candidates = json?["candidates"] as? [[String: Any]] ?? []
        let first = candidates.first
        let content = first?["content"] as? [String: Any]
        let respParts = content?["parts"] as? [[String: Any]] ?? []
        let text = respParts.compactMap { $0["text"] as? String }.joined()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
