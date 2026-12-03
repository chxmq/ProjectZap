import Foundation

/// Every Gemini call Zap makes, by job. Each job has a model chain (best first, then a
/// cheaper fallback), a thinking level and, for screenshots, an image resolution.
/// Models current as of December 2026.
enum GeminiJob {
    case answer, plan, ground, recover, pick

    var models: [String] {
        switch self {
        case .answer, .plan, .ground: ["gemini-4-hydrogen", "gemini-3.5-flash-lite"]
        case .recover: ["gemini-4-hydrogen", "gemini-3.8-flash"]
        case .pick: ["gemini-3.5-flash-lite"]
        }
    }

    /// Gemini 4 cannot turn thinking off; LOW keeps a step responsive.
    var thinkingLevel: String {
        switch self {
        case .recover: "MEDIUM"
        case .answer, .plan, .ground, .pick: "LOW"
        }
    }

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

/// One request to `generateContent`, built without touching the network so it can be tested.
struct GeminiRequest {
    struct Image {
        let base64: String
        let mimeType: String
    }

    var system: String?
    var prompt: String
    var images: [Image] = []
    /// Ask for JSON; with a schema, Gemini is held to it.
    var json = false
    /// Standard JSON Schema (lowercase types), sent as `responseJsonSchema`.
    var schema: [String: Any]?

    /// `optional` options are the newest request fields; they are dropped when a model refuses them.
    func body(for job: GeminiJob, includeOptional: Bool = true) -> [String: Any] {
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

    /// The model's reply text, without any thought summaries.
    static func replyText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = (root["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any] else { return nil }
        let text = ((content["parts"] as? [[String: Any]]) ?? [])
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// A 400 that names one of the optional fields: the model is older and does not know it.
    static func rejectsOptionalField(status: Int, body: Data) -> Bool {
        guard status == 400 else { return false }
        let text = String(decoding: body, as: UTF8.self).lowercased()
        return ["thinking", "media_resolution", "mediaresolution", "unknown name"].contains { text.contains($0) }
    }
}

enum GeminiClient {
    static let endpoint = "https://generativelanguage.googleapis.com/v1beta/models"

    /// Runs the job's model chain until one answers. A bad key stops at once; a model that is
    /// missing or overloaded hands over to the next.
    static func generate(_ request: GeminiRequest, job: GeminiJob, session: URLSession = .shared) async throws -> String {
        let key = AppSettings.normalizeSingleLineSecret(await AppSettings.shared.snapshot().apiKey(for: .gemini) ?? "")
        guard !key.isEmpty else { throw ZapError("Add your Gemini API key in Settings → AI Provider.") }

        var lastError: Error = ZapError("No reply from Gemini.")
        for model in job.models {
            for includeOptional in [true, false] {
                var urlRequest = URLRequest(url: URL(string: "\(endpoint)/\(model):generateContent")!)
                urlRequest.httpMethod = "POST"
                urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                urlRequest.setValue(key, forHTTPHeaderField: "x-goog-api-key")
                urlRequest.timeoutInterval = job.timeout
                urlRequest.httpBody = try JSONSerialization.data(withJSONObject: request.body(for: job, includeOptional: includeOptional))
                do {
                    let (data, response) = try await session.data(for: urlRequest)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if includeOptional, GeminiRequest.rejectsOptionalField(status: status, body: data) { continue }
                    guard (200..<300).contains(status) else {
                        lastError = ZapError(LLMErrorParsing.friendlyMessage(from: data, status: status))
                        if status == 401 || status == 403 { throw lastError }
                        break
                    }
                    if let text = GeminiRequest.replyText(from: data) {
                        DebugLogger.log("GEMINI", "\(job) answered by \(model)")
                        return text
                    }
                    break
                } catch let error as ZapError {
                    throw error
                } catch {
                    lastError = error
                    break
                }
            }
        }
        throw lastError
    }
}
