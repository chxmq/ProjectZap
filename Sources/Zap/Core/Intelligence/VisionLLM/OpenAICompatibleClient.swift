import AppKit
import Foundation

/// Reusable OpenAI-compatible chat-completions client.
///
/// Used by every backend that speaks the `/v1/chat/completions` wire format:
/// **OpenAI** (`api.openai.com`), **Groq** (`api.groq.com/openai`),
/// **Ollama** (`localhost:11434/v1`), and any user-configured custom
/// endpoint (LM Studio, llama.cpp server, vLLM, OpenRouter, etc.).
///
/// Anthropic and Gemini have their own bespoke wire formats and keep their
/// own provider implementations.
struct OpenAICompatibleClient {
    /// Where to POST chat completions to. Must already include `/v1` if the
    /// server expects it (e.g. `https://api.openai.com/v1`).
    let baseURL: URL

    /// Bearer token (OpenAI key, Groq key, custom endpoint token, …).
    /// `nil` means no `Authorization` header — appropriate for unauthenticated
    /// local servers like default Ollama / LM Studio.
    let apiKey: String?

    /// Free-form provider tag used for error attribution in logs / toasts.
    let providerName: String

    /// Per-provider request timeout. Local backends need to be much higher
    /// than cloud ones because a 7-30B vision model on Apple Silicon can
    /// easily take 30-60s for a screenshot summary.
    let requestTimeout: TimeInterval

    /// `true` for cloud backends that REQUIRE a Bearer key (OpenAI, Groq,
    /// proxied OpenRouter). When set, an empty / nil `apiKey` short-circuits
    /// to a clear "Add an API key" error instead of letting the request go
    /// out unauthenticated and bouncing back as an opaque 401.
    /// Local backends (Ollama, FastVLM, LM Studio …) leave this `false`
    /// because anonymous access is the common case there.
    let requiresAPIKey: Bool

    init(
        baseURL: URL,
        apiKey: String?,
        providerName: String,
        requestTimeout: TimeInterval = 60,
        requiresAPIKey: Bool = false
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.providerName = providerName
        self.requestTimeout = requestTimeout
        self.requiresAPIKey = requiresAPIKey
    }

    /// Sends a chat-completions request with optional inlined image content
    /// parts and returns the assistant text. Throws a descriptive `NSError`
    /// on transport / auth / server errors.
    ///
    /// `extraBody` lets a provider stamp server-specific extension fields
    /// onto the JSON body — used for example by Ollama to carry
    /// `keep_alive`, which keeps the model resident in RAM between calls
    /// and is the single biggest local-latency win available.
    func chat(
        system: String,
        userText: String,
        images: [NSImage],
        model: String,
        maxImageDimension: CGFloat,
        temperature: Double = 0.2,
        maxTokens: Int = 900,
        extraBody: [String: Any] = [:]
    ) async throws -> String {
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if requiresAPIKey, trimmedKey.isEmpty {
            // Surface the *real* fix path (set a key in Settings) instead of
            // letting the request go out anonymous and come back as an
            // unsigned 401 the user can't act on.
            throw NSError(
                domain: "Zap",
                code: 50,
                userInfo: [NSLocalizedDescriptionKey: "Add a \(providerName) API key in Zap Settings → AI Provider."]
            )
        }

        let url = baseURL.appendingPathComponent("chat/completions")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = requestTimeout
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !trimmedKey.isEmpty {
            req.addValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }

        var userContent: [[String: Any]] = [
            ["type": "text", "text": userText],
        ]
        for img in images.prefix(3) {
            guard let data = await LLMImageEncoding.jpegData(from: img, maxDimension: maxImageDimension) else { continue }
            let b64 = data.base64EncodedString()
            userContent.append([
                "type": "image_url",
                "image_url": ["url": "data:image/jpeg;base64,\(b64)"],
            ])
        }

        var body: [String: Any] = [
            "model": model,
            "temperature": temperature,
            "max_tokens": maxTokens,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": userContent],
            ],
        ]
        for (k, v) in extraBody { body[k] = v }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        // One retry on transient 5xx / network blips so a single
        // upstream hiccup doesn't surface as a hard error in the HUD.
        // `LLMRetry.perform` re-raises auth / request-shape errors
        // immediately so the user still sees actionable failures fast.
        // Capture `req` immutably to satisfy Swift 6 sendable checks.
        let providerLabel = providerName
        let request = req
        let (data, resp) = try await LLMRetry.perform {
            try await URLSession.shared.data(for: request)
        }
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(
                domain: providerLabel,
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid response from \(providerLabel)."]
            )
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let msg = LLMErrorParsing.friendlyMessage(from: data, status: http.statusCode)
            throw NSError(
                domain: providerLabel,
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: msg]
            )
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let choices = json?["choices"] as? [[String: Any]]
        let message = choices?.first?["message"] as? [String: Any]
        let content = message?["content"] as? String
        return content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
