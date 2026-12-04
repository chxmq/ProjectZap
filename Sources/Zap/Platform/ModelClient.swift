import Foundation
import ImageIO
import AppKit

/// Every model call Zap makes, by job. Each provider has a chain per job (best first, then a
/// faster fallback); a model the learner picks in Settings goes first. Models as of December 2026.
enum ModelJob {
    case answer, plan, ground, recover, pick

    func models(for provider: LLMBackend, chosen: String) -> [String] {
        let tuned: [String]
        switch provider {
        case .gemini:
            switch self {
            case .answer, .plan, .ground: tuned = ["gemini-4-hydrogen", "gemini-3.5-flash-lite"]
            case .recover: tuned = ["gemini-4-hydrogen", "gemini-3.8-flash"]
            case .pick: tuned = ["gemini-3.5-flash-lite"]
            }
        case .anthropic: tuned = self == .pick ? ["claude-haiku-5-5"] : ["claude-opus-5-5", "claude-sonnet-5-5"]
        case .openAI: tuned = self == .pick ? ["gpt-6-luna"] : ["gpt-6.1-terra", "gpt-6-luna"]
        case .groq: tuned = ["qwen/qwen3.8-27b"]
        case .ollama, .customLocal: tuned = []
        }
        let chosen = chosen.trimmingCharacters(in: .whitespacesAndNewlines)
        if chosen.isEmpty || chosen == provider.defaultModel { return tuned.isEmpty ? [provider.defaultModel] : tuned }
        return [chosen] + tuned.filter { $0 != chosen }
    }

    /// Gemini 4 cannot turn thinking off; LOW keeps a step responsive.
    var thinkingLevel: String { self == .recover ? "MEDIUM" : "LOW" }

    /// Claude and GPT reasoning effort: low keeps a step quick; recovering a lost step earns more.
    var effort: String { self == .recover ? "medium" : "low" }

    /// Finding a small control needs every pixel; reading text does not.
    var imageResolution: String {
        self == .ground ? "MEDIA_RESOLUTION_ULTRA_HIGH" : "MEDIA_RESOLUTION_HIGH"
    }

    var maxOutputTokens: Int {
        switch self {
        case .answer, .plan, .recover: 32_768
        case .ground: 8_192
        case .pick: 1_024
        }
    }

    var timeout: TimeInterval {
        switch self {
        case .plan: 90
        case .answer, .recover: 60
        case .ground: 40
        case .pick: 30
        }
    }
}

extension LLMBackend {
    var needsAPIKey: Bool { self != .ollama && self != .customLocal }

    /// Claude answers in pixels of the image it was sent and is told not to use a 0–1000 grid;
    /// Gemini, GPT and Qwen are asked for the 0–1000 grid, which survives any resizing on their side.
    var groundsInPixels: Bool { self == .anthropic }
}

/// Which provider to call and how to reach it, read on the main actor before a request.
struct ModelRoute: Sendable {
    let provider: LLMBackend
    let chosenModel: String
    let apiKey: String
    let ollamaBaseURL: String
    let customBaseURL: String
    /// DebugLogger.runID, read here on the main actor: generate logs off it, where the static would race.
    var runID = ""

    func endpoint(model: String) -> URL? {
        switch provider {
        case .gemini: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")
        case .anthropic: URL(string: "https://api.anthropic.com/v1/messages")
        case .openAI: URL(string: "https://api.openai.com/v1/chat/completions")
        case .groq: URL(string: "https://api.groq.com/openai/v1/chat/completions")
        case .ollama: URL(string: Self.trimmed(ollamaBaseURL) + "/api/chat")
        case .customLocal: URL(string: Self.trimmed(customBaseURL) + "/chat/completions")
        }
    }

    /// Whether requests stay on this Mac, judged by address: a "local" provider can point at any server.
    var onDevice: Bool {
        switch provider {
        case .gemini, .anthropic, .openAI, .groq: false
        case .ollama: Self.isOnThisMac(ollamaBaseURL)
        case .customLocal: Self.isOnThisMac(customBaseURL)
        }
    }

    static func isOnThisMac(_ baseURL: String) -> Bool {
        guard let host = URL(string: trimmed(baseURL))?.host()?.lowercased() else { return false }
        return ["localhost", "127.0.0.1", "::1"].contains(host)
    }

    private static func trimmed(_ url: String) -> String {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

enum ModelClient {
    /// The provider chosen in Settings.
    @MainActor static func route() -> ModelRoute {
        let settings = AppSettings.shared
        let provider = settings.llmBackend
        let key = AppSettings.normalizeSingleLineSecret(settings.snapshot().apiKey(for: provider) ?? "")
        return ModelRoute(provider: provider, chosenModel: settings.llmModel, apiKey: key,
                          ollamaBaseURL: settings.ollamaBaseURL, customBaseURL: settings.customLocalBaseURL,
                          runID: DebugLogger.runID)
    }

    /// Calls the running guide may still make; nil means no cap (answer mode, outside a guide).
    @MainActor static var callBudget: Int?
    /// Tokens and time of the last answered call, read by the eval right after its call.
    @MainActor static var lastUsage: (input: Int, output: Int, ms: Int, model: String)?
    /// Where every model call goes unless the caller passes its own; tests swap in a stubbed session.
    /// Not main-actor: it is read as generate's default argument, in the caller's context.
    static var session: URLSession = .shared
    /// Whether each Ollama model ("<base URL> <model>") takes images, asked once per app session.
    @MainActor private static var ollamaSeesImages: [String: Bool] = [:]

    @MainActor private static func spendCall() -> Bool {
        guard let left = callBudget else { return true }
        guard left > 0 else { return false }
        callBudget = left - 1
        return true
    }

    /// Runs the job's model chain on the chosen provider until one answers. A bad key stops at
    /// once; a model that is missing, overloaded or refuses a newer field hands over.
    static func generate(_ request: ModelRequest, job: ModelJob, session: URLSession = ModelClient.session) async throws -> String {
        let route = await route()
        let provider = route.provider
        if provider.needsAPIKey, route.apiKey.isEmpty {
            throw ZapError("Add your \(provider.displayName) API key in Settings → AI Provider.")
        }
        let frontID = await MainActor.run {
            [TargetAppTracker.shared.targetBundleID, NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""]
        }
        if frontID.contains(where: { GuideConfig.blocksCloud(bundleID: $0, onDevice: route.onDevice) }) {
            throw ZapError("Zap doesn't send a password manager's screen to \(provider.displayName). Switch to a local model in Settings → AI Provider to get help here.")
        }
        guard await spendCall() else {
            DebugLogger.log("MODEL", "\(job) skipped: task call budget used up")
            throw ZapError("Zap has asked the AI enough times for this task. Follow the description, or press Esc and try again.")
        }

        // Zap reads the screen: a local model that can't take images would answer blind.
        if provider == .ollama, !request.images.isEmpty, let ollama = OllamaService(baseString: route.ollamaBaseURL) {
            let model = job.models(for: provider, chosen: route.chosenModel)[0]
            let key = "\(route.ollamaBaseURL) \(model)"
            var sees = await MainActor.run { ollamaSeesImages[key] }
            if sees == nil, let answer = try? await ollama.seesImages(model, session: session) {
                sees = answer
                await MainActor.run { ollamaSeesImages[key] = answer }   // a failed or unclear lookup is asked again
            }
            if sees == false {
                throw ZapError("\(model) can't read images, and Zap works from your screen. Pick a vision model such as \(LLMBackend.ollama.defaultModel) in Settings → AI Provider.")
            }
        }

        var lastError: Error = ZapError("No reply from \(provider.displayName).")
        for model in job.models(for: provider, chosen: route.chosenModel) {
            guard let url = route.endpoint(model: model) else {
                throw ZapError("The \(provider.displayName) address in Settings is not a valid URL.")
            }
            for includeOptional in [true, false] {
                try Task.checkCancellation()
                var urlRequest = URLRequest(url: url)
                urlRequest.httpMethod = "POST"
                // A laptop model reads an 8K-token prompt or a full screenshot far slower than a cloud one.
                urlRequest.timeoutInterval = job.timeout * (provider.needsAPIKey ? 1 : 3)
                urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let body: [String: Any]
                switch provider {
                case .gemini:
                    urlRequest.setValue(route.apiKey, forHTTPHeaderField: "x-goog-api-key")
                    body = request.geminiBody(for: job, includeOptional: includeOptional)
                case .anthropic:
                    urlRequest.setValue(route.apiKey, forHTTPHeaderField: "x-api-key")
                    urlRequest.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
                    if includeOptional, ModelRequest.takesRefusalFallback(model) {
                        urlRequest.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
                    }
                    body = request.anthropicBody(model: model, job: job, includeOptional: includeOptional)
                case .ollama:
                    body = request.ollamaBody(model: model, job: job, includeOptional: includeOptional)
                case .openAI, .groq, .customLocal:
                    if !route.apiKey.isEmpty { urlRequest.setValue("Bearer \(route.apiKey)", forHTTPHeaderField: "Authorization") }
                    body = request.chatBody(model: model, job: job, provider: provider, includeOptional: includeOptional)
                }
                urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
                do {
                    let started = Date()
                    let (data, response) = try await session.data(for: urlRequest)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if includeOptional, ModelRequest.rejectsOptionalField(status: status, body: data) { continue }
                    guard (200..<300).contains(status) else {
                        lastError = ZapError(LLMErrorParsing.friendlyMessage(from: data, status: status, provider: provider))
                        DebugLogger.log("MODEL", "\(job) \(provider.rawValue)/\(model) failed \(status): \(String(decoding: data.prefix(300), as: UTF8.self))")
                        if ModelRequest.isBadKey(status: status, body: data) { throw lastError }
                        break
                    }
                    // Any 2xx is billed, even an empty, thinking-only or refused reply: count it before parsing.
                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                    let used = ModelRequest.usage(from: data, provider: provider) ?? (0, 0)
                    DebugLogger.event("usage", ["job": "\(job)", "provider": provider.rawValue, "model": model,
                                                "in": used.input, "out": used.output, "ms": ms,
                                                "images": request.images.count, "run": route.runID,
                                                "onDevice": route.onDevice])
                    await MainActor.run { lastUsage = (used.input, used.output, ms, model) }
                    if let text = ModelRequest.replyText(from: data, provider: provider) {
                        DebugLogger.log("MODEL", "\(job) answered by \(provider.rawValue)/\(model)")
                        return text
                    }
                    if ModelRequest.refused(data) { throw ZapError("\(provider.displayName) declined to answer this one.") }
                    break
                } catch let error as ZapError {
                    throw error
                } catch let error where Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    throw error   // the user stopped: handing over would bill another model
                } catch let error as URLError where !provider.needsAPIKey && error.code != .timedOut {
                    // A timeout means the local server answered too slowly, not that it is down.
                    lastError = ZapError("Zap couldn't reach \(provider.displayName) at \(url.host ?? url.absoluteString). Is it running? (\(error.localizedDescription))")
                    break
                } catch {
                    DebugLogger.log("MODEL", "\(job) \(provider.rawValue)/\(model) failed: \(error.localizedDescription)")
                    lastError = (error as? URLError).flatMap { LLMErrorParsing.networkMessage(for: $0, provider: provider) }
                        .map(ZapError.init) ?? error
                    break
                }
            }
        }
        throw lastError
    }

    /// Pixel size of a base64 screenshot, read from its header without decoding the image.
    static func pixelSize(ofBase64 base64: String) -> CGSize? {
        guard let data = Data(base64Encoded: base64),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }
}
