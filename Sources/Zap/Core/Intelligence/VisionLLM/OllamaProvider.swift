import AppKit
import Foundation

/// Local Ollama daemon. Uses Ollama's **native** `/api/chat` endpoint
/// (NOT the OpenAI-compat shim at `/v1/chat/completions`) because:
///
/// 1. Native API exposes the `think` parameter, which routes reasoning
///    away from `content`. Qwen3-VL is a hybrid thinking model — without
///    this, reasoning silently consumes the token budget and leaves
///    `content` empty.
/// 2. Native API accepts `options.num_ctx` directly, so we can lift
///    Ollama's default 4K context up to 16K. Default 4K silently
///    truncates Zap's typical input (image + accessibility + OCR).
/// 3. Native API gives us streaming-ready architecture for a future
///    pass without wire-format changes.
///
/// The default model is **Qwen3-VL 8B** (`qwen3-vl:8b`).
struct OllamaProvider: LLMProvider {
    /// Cap the long edge of any screenshot we send to a local model.
    /// Vision-token prefill grows ~quadratically with resolution.
    private static let maxLocalImageDimension: CGFloat = 1280

    /// Output budget. Generous because Qwen3-VL still emits some
    /// reasoning tokens even with `think:false`; the actual content
    /// comes after, and we'd rather pay an extra second than truncate
    /// the structured answer.
    private static let numPredict = 1500

    /// Larger than Ollama's default 4K; comfortably fits our trimmed
    /// prompt budget plus the image tokens without ballooning RAM.
    private static let numCtx = 16384

    /// Keep model resident for half an hour after each call. First Zap
    /// pays the cold-load cost; every subsequent Zap inside the window
    /// starts hot.
    private static let keepAlive = "30m"

    func summarizeContext(_ input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await chat(
            system: LLMPrompts.contextSystemAppendingResponseLanguage(input),
            userText: LLMPrompts.context(input, budget: .local),
            images: input.images,
            settings: settings
        )
    }

    func answerQuestion(question: String, input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await chat(
            system: LLMPrompts.askSystemAppendingResponseLanguage(input),
            userText: LLMPrompts.answer(question: question, input: input, budget: .local),
            images: input.images,
            settings: settings
        )
    }

    private func chat(system: String, userText: String, images: [NSImage], settings: AppSettingsSnapshot) async throws -> String {
        let trimmed = settings.ollamaBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: trimmed) else {
            throw NSError(domain: "Zap", code: 60, userInfo: [
                NSLocalizedDescriptionKey: "Invalid Ollama URL — set it in Settings.",
            ])
        }

        let dim = min(Self.maxLocalImageDimension, CGFloat(settings.maxImageDimension))
        var imageStrings: [String] = []
        for img in images.prefix(3) {
            // Native /api/chat takes raw base64 strings (not data URLs).
            // Use JPEG to keep them small over loopback.
            if let data = await LLMImageEncoding.jpegData(from: img, maxDimension: dim) {
                imageStrings.append(data.base64EncodedString())
            }
        }

        var userMessage: [String: Any] = ["role": "user", "content": userText]
        if !imageStrings.isEmpty {
            userMessage["images"] = imageStrings
        }

        let body: [String: Any] = [
            "model": settings.llmModel,
            "stream": false,
            // Disable thinking. Qwen3-VL 8B is a hybrid: with this off, any
            // reasoning it still produces is routed to `message.thinking`,
            // and `message.content` carries the actual answer.
            "think": false,
            "keep_alive": Self.keepAlive,
            "messages": [
                ["role": "system", "content": system],
                userMessage,
            ],
            "options": [
                "num_ctx": Self.numCtx,
                "num_predict": Self.numPredict,
                "temperature": 0.2,
            ],
        ]

        var req = URLRequest(url: base.appendingPathComponent("api/chat"))
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "Ollama", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid response from Ollama.",
            ])
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            // Ollama errors come back as `{"error": "..."}` — pull the
            // human-readable message out before surfacing it.
            var msg = "HTTP \(http.statusCode)"
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = json["error"] as? String, !err.isEmpty {
                msg = err
            } else if !raw.isEmpty {
                msg = "HTTP \(http.statusCode): " + raw.prefix(400)
            }
            throw NSError(domain: "Ollama", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: msg,
            ])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String
        else {
            throw NSError(domain: "Ollama", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "Ollama returned an unexpected response shape.",
            ])
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
