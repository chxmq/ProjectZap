import AppKit
import Foundation

struct AnthropicProvider: LLMProvider {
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
        guard let key = settings.apiKey, !key.isEmpty else {
            throw NSError(domain: "Zap", code: 52, userInfo: [NSLocalizedDescriptionKey: "Add an API key in Zap Settings"])
        }

        var content: [[String: Any]] = [
            ["type": "text", "text": prompt],
        ]

        let dim = CGFloat(settings.maxImageDimension)
        for img in images.prefix(3) {
            guard let data = await LLMImageEncoding.jpegData(from: img, maxDimension: dim) else { continue }
            let b64 = data.base64EncodedString()
            content.append([
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": "image/jpeg",
                    "data": b64
                ]
            ])
        }

        let body: [String: Any] = [
            "model": settings.llmModel,
            "max_tokens": 900,
            "temperature": 0.2,
            "system": system,
            "messages": [
                [
                    "role": "user",
                    "content": content
                ]
            ]
        ]

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.addValue(key, forHTTPHeaderField: "x-api-key")
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.addValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 60

        // Auto-retry once on 5xx / transport blips. Anthropic occasionally
        // returns 529 ("overloaded_error") under load; without this the
        // user saw a flaky red toast for what was usually a 1-second
        // upstream hiccup. Capture `req` immutably to satisfy Swift 6.
        let request = req
        let (data, resp) = try await LLMRetry.perform {
            try await URLSession.shared.data(for: request)
        }
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "Zap", code: 53, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let msg = LLMErrorParsing.friendlyMessage(from: data, status: http.statusCode)
            throw NSError(domain: "Anthropic", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let parts = json?["content"] as? [[String: Any]] ?? []
        let text = parts.compactMap { ($0["text"] as? String) }.joined()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
