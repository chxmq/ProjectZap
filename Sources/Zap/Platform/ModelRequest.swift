import Foundation

/// One request, in no provider's dialect: a system prompt, the prompt, screenshots and the JSON
/// wanted back. Each provider's body is built from it without touching the network, so it is tested.
struct ModelRequest {
    struct Image {
        let base64: String
        let mimeType: String
    }

    var system: String?
    var prompt: String
    var images: [Image] = []
    /// Ask for JSON; with a schema, the model is held to it where the provider can.
    var json = false
    /// Standard JSON Schema (lowercase types).
    var schema: [String: Any]?

    // "Optional" fields are the newest request options; they are dropped when a model refuses them.

    // MARK: Gemini (generateContent)

    func geminiBody(for job: ModelJob, includeOptional: Bool = true) -> [String: Any] {
        var parts: [[String: Any]] = [["text": prompt]]
        for image in images {
            var part: [String: Any] = ["inlineData": ["mimeType": image.mimeType, "data": image.base64]]
            if includeOptional { part["mediaResolution"] = ["level": job.imageResolution] }
            parts.append(part)
        }
        var config: [String: Any] = ["maxOutputTokens": job.maxOutputTokens]
        if json || schema != nil { config["responseMimeType"] = "application/json" }
        if let schema { config["responseJsonSchema"] = schema }
        if includeOptional { config["thinkingConfig"] = ["thinkingLevel": job.thinkingLevel] }
        var body: [String: Any] = ["contents": [["role": "user", "parts": parts]], "generationConfig": config]
        if let system { body["systemInstruction"] = ["parts": [["text": system]]] }
        return body
    }

    // MARK: Claude (Messages API)

    /// Non-streaming replies stay under this so a slow answer never outlives the HTTP timeout.
    static let anthropicMaxTokens = 16_000

    func anthropicBody(model: String, job: ModelJob, includeOptional: Bool = true) -> [String: Any] {
        // Images first, then the words about them.
        var content: [[String: Any]] = images.map {
            ["type": "image", "source": ["type": "base64", "media_type": $0.mimeType, "data": $0.base64]]
        }
        content.append(["type": "text", "text": prompt])
        var body: [String: Any] = [
            "model": model,
            "max_tokens": min(job.maxOutputTokens, Self.anthropicMaxTokens),
            "messages": [["role": "user", "content": content]],
        ]
        if let system { body["system"] = system }
        if includeOptional {
            // Thinking stays adaptive (it cannot be turned off on these models); effort sets its depth.
            var output: [String: Any] = ["effort": job.effort]
            if let schema { output["format"] = ["type": "json_schema", "schema": Self.strictSchema(schema)] }
            body["output_config"] = output
            // A safety decline on the large models is re-run on the model Anthropic picks.
            if Self.takesRefusalFallback(model) { body["fallbacks"] = "default" }
        }
        return body
    }

    static func takesRefusalFallback(_ model: String) -> Bool {
        model.hasPrefix("claude-") && !model.contains("haiku")
    }

    /// Claude's structured output needs `additionalProperties: false` on every object and has
    /// no numeric or length limits; Zap checks those itself after decoding.
    static func strictSchema(_ schema: [String: Any]) -> [String: Any] {
        var s = schema
        for key in ["minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "multipleOf",
                    "minLength", "maxLength", "minItems", "maxItems"] { s[key] = nil }
        if let properties = s["properties"] as? [String: Any] {
            s["properties"] = properties.mapValues { ($0 as? [String: Any]).map(strictSchema) ?? $0 }
        }
        if let items = s["items"] as? [String: Any] { s["items"] = strictSchema(items) }
        if s["type"] as? String == "object" { s["additionalProperties"] = false }
        return s
    }

    // MARK: OpenAI-compatible (OpenAI, Groq, Ollama, any local server)

    func chatBody(model: String, job: ModelJob, provider: LLMBackend, includeOptional: Bool = true) -> [String: Any] {
        var parts: [[String: Any]] = [["type": "text", "text": prompt]]
        for image in images {
            var url: [String: Any] = ["url": "data:\(image.mimeType);base64,\(image.base64)"]
            if includeOptional { url["detail"] = "high" }
            parts.append(["type": "image_url", "image_url": url])
        }
        var messages: [[String: Any]] = []
        if let system { messages.append(["role": "system", "content": system]) }
        messages.append(["role": "user", "content": parts])
        var body: [String: Any] = ["model": model, "messages": messages, "max_completion_tokens": job.maxOutputTokens]
        if includeOptional {
            if let schema {
                body["response_format"] = ["type": "json_schema", "json_schema": ["name": "reply", "schema": schema]]
            } else if json {
                body["response_format"] = ["type": "json_object"]
            }
            switch provider {
            case .openAI: body["reasoning_effort"] = job.effort
            // Local Qwen thinks for a long time on a laptop; a step should not wait for it.
            case .ollama: body["reasoning_effort"] = "none"
            default: break
            }
        }
        return body
    }

    // MARK: Replies

    /// The model's reply text, without thinking.
    static func replyText(from data: Data, provider: LLMBackend) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let text: String
        switch provider {
        case .gemini:
            guard let content = (root["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any] else { return nil }
            text = ((content["parts"] as? [[String: Any]]) ?? [])
                .filter { ($0["thought"] as? Bool) != true }
                .compactMap { $0["text"] as? String }
                .joined()
        case .anthropic:
            guard root["stop_reason"] as? String != "refusal" else { return nil }
            text = ((root["content"] as? [[String: Any]]) ?? [])
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined()
        case .openAI, .groq, .ollama, .customLocal:
            let message = (root["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
            if let s = message?["content"] as? String {
                text = s
            } else {
                text = ((message?["content"] as? [[String: Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
            }
        }
        let reply = withoutThinkTags(text).trimmingCharacters(in: .whitespacesAndNewlines)
        return reply.isEmpty ? nil : reply
    }

    /// Local reasoning models can put their thinking inline in `<think>` tags.
    static func withoutThinkTags(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?s)<think>.*?</think>"#, with: "", options: .regularExpression)
    }

    static func refused(_ data: Data) -> Bool {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["stop_reason"] as? String == "refusal"
    }

    /// A 400 that names one of the optional fields: the model or server is older and does not know it.
    static func rejectsOptionalField(status: Int, body: Data) -> Bool {
        guard status == 400 || status == 422 else { return false }
        let text = String(decoding: body, as: UTF8.self).lowercased()
        return ["thinking", "media_resolution", "mediaresolution", "unknown name", "output_config", "effort",
                "fallbacks", "response_format", "json_schema", "reasoning_effort", "detail", "unsupported parameter",
                "unrecognized"].contains { text.contains($0) }
    }
}
