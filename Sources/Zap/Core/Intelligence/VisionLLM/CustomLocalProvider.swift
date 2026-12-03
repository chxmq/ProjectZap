import AppKit
import Foundation

/// Generic OpenAI-compatible local endpoint — the escape hatch for users
/// running LM Studio, llama.cpp server, vLLM, Text-Generation-WebUI,
/// LiteLLM, OpenRouter, or any other server that exposes
/// `/v1/chat/completions`.
///
/// Unlike `OllamaProvider`, the user-supplied `customLocalBaseURL` is
/// expected to already include the trailing `/v1` if their server needs
/// it — different runtimes mount the chat endpoint at different paths.
///
/// Authentication is optional. If the user enters an API key (stored in
/// Keychain like other backends), it's sent as `Authorization: Bearer …`.
struct CustomLocalProvider: LLMProvider {
    /// Same local-friendly tuning used by `OllamaProvider` — capped image,
    /// trimmed prompt budget, and shorter generation tail.
    private static let maxLocalImageDimension: CGFloat = 1280
    private static let maxLocalTokens = 400

    func summarizeContext(_ input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        // Custom Local typically points at a small VLM (FastVLM, SmolVLM,
        // Phi-mini, …). Those choke on strict instruction-heavy system
        // prompts; the light variants produce much cleaner factual output.
        // Temperature 0 makes the demo deterministic.
        try await chat(
            system: LLMPrompts.lightContextSystemAppendingResponseLanguage(input),
            userText: LLMPrompts.context(input, budget: .local),
            images: input.images,
            settings: settings
        )
    }

    func answerQuestion(question: String, input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await chat(
            system: LLMPrompts.lightAskSystemAppendingResponseLanguage(input),
            userText: LLMPrompts.answer(question: question, input: input, budget: .local),
            images: input.images,
            settings: settings
        )
    }

    private func chat(
        system: String,
        userText: String,
        images: [NSImage],
        settings: AppSettingsSnapshot
    ) async throws -> String {
        var lastError: Error?
        for endpoint in try candidateBaseURLs(for: settings) {
            do {
                return try await chatWithModelFallback(
                    baseURL: endpoint,
                    settings: settings,
                    system: system,
                    userText: userText,
                    images: images
                )
            } catch {
                lastError = error
                if shouldTryNextEndpoint(error) {
                    continue
                }
                throw error
            }
        }
        throw lastError ?? NSError(
            domain: "Custom Local",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "Could not reach any local endpoint."]
        )
    }

    private func chatWithModelFallback(
        baseURL: URL,
        settings: AppSettingsSnapshot,
        system: String,
        userText: String,
        images: [NSImage]
    ) async throws -> String {
        let client = OpenAICompatibleClient(
            baseURL: baseURL,
            apiKey: settings.apiKey, // optional Bearer; nil-or-empty is fine
            providerName: "Custom Local",
            requestTimeout: 180
        )
        do {
            return try await client.chat(
                system: system,
                userText: userText,
                images: images,
                model: settings.llmModel,
                maxImageDimension: localImageDimension(settings: settings),
                temperature: 0.0,
                maxTokens: Self.maxLocalTokens
            )
        } catch {
            guard isModelNotFound(error),
                  let discovered = try await discoverFirstModel(baseURL: baseURL, bearer: settings.apiKey),
                  discovered != settings.llmModel
            else {
                throw error
            }
            return try await client.chat(
                system: system,
                userText: userText,
                images: images,
                model: discovered,
                maxImageDimension: localImageDimension(settings: settings),
                temperature: 0.0,
                maxTokens: Self.maxLocalTokens
            )
        }
    }

    private func candidateBaseURLs(for settings: AppSettingsSnapshot) throws -> [URL] {
        let trimmed = settings.customLocalBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            throw NSError(domain: "Zap", code: 61, userInfo: [
                NSLocalizedDescriptionKey: "Invalid base URL — set it in Settings.",
            ])
        }
        // FastVLM in this repo runs on 127.0.0.1:8080 by default. If the user
        // still has a stale localhost:1234 setting, we fail over automatically.
        var urls = [url]
        let host = (url.host ?? "").lowercased()
        let looksLocal = host == "localhost" || host == "127.0.0.1"
        if looksLocal && url.port == 1234 {
            if let fastVLM = URL(string: "http://127.0.0.1:8080/v1"), fastVLM != url { urls.append(fastVLM) }
            if let fastVLMAlt = URL(string: "http://localhost:8080/v1"), fastVLMAlt != url { urls.append(fastVLMAlt) }
        }
        return urls
    }

    private func shouldTryNextEndpoint(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.code == NSURLErrorCannotConnectToHost
            || ns.code == NSURLErrorCannotFindHost
            || ns.code == NSURLErrorNotConnectedToInternet
            || ns.code == NSURLErrorTimedOut
    }

    private func isModelNotFound(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.code == 404 { return true }
        let lower = ns.localizedDescription.lowercased()
        return lower.contains("model") && (
            lower.contains("not found")
                || lower.contains("does not exist")
                || lower.contains("unknown model")
        )
    }

    private func discoverFirstModel(baseURL: URL, bearer: String?) async throws -> String? {
        let url = baseURL.appendingPathComponent("models")
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        req.httpMethod = "GET"
        let token = bearer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            return nil
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = json["data"] as? [[String: Any]]
        {
            for item in list {
                if let id = item["id"] as? String, !id.isEmpty {
                    return id
                }
            }
        }
        if let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for item in list {
                if let id = item["id"] as? String, !id.isEmpty {
                    return id
                }
            }
        }
        return nil
    }

    private func localImageDimension(settings: AppSettingsSnapshot) -> CGFloat {
        min(Self.maxLocalImageDimension, CGFloat(settings.maxImageDimension))
    }
}
