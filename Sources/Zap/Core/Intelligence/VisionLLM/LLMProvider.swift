import AppKit
import Foundation

/// One prior round in the same conversation, used by Live mode to give
/// the model enough context to resolve follow-ups like "how do I fix it?"
/// or "explain that part more". Kept deliberately tiny — just the user's
/// utterance and the model's reply, no metadata, because the prompt
/// template will truncate aggressively before sending.
struct VisionLLMConversationTurn: Equatable {
    let user: String
    let assistant: String
}

struct VisionLLMInput {
    let userPrompt: String
    let voiceTranscript: String
    let onScreenTextAX: String
    let onScreenTextOCR: String
    let images: [NSImage]
    let windowTitle: String?
    let appName: String?
    /// Sarvam-style locale (`hi-IN`, …). When non-English, appended to system prompts so replies match the user's language.
    var responseLanguageCode: String? = nil
    /// Recent prior turns in this same conversation, oldest → newest.
    /// Live mode populates this so the model can resolve pronouns and
    /// follow-up references; one-shot Asks and Capture leave it empty.
    /// Always treat as bounded — `LLMPrompts.answer` truncates further.
    var conversationHistory: [VisionLLMConversationTurn] = []
}

protocol LLMProvider {
    /// Both methods take an `AppSettingsSnapshot` captured on the main
    /// actor by the caller. Reading mutable `AppSettings` properties from
    /// inside an off-main-actor provider would race the SwiftUI thread
    /// that publishes those properties.
    func summarizeContext(_ input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String
    func answerQuestion(question: String, input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String
}

enum LLMProviderFactory {
    static func provider(for backend: LLMBackend) -> LLMProvider {
        switch backend {
        case .openAI: OpenAIProvider()
        case .anthropic: AnthropicProvider()
        case .gemini: GeminiProvider()
        case .groq: GroqProvider()
        case .ollama: OllamaProvider()
        case .customLocal: CustomLocalProvider()
        }
    }
}

/// Pulls the human-readable error message out of a provider's JSON body
/// (OpenAI, Anthropic, and Gemini all use slightly different shapes), so
/// our UI shows e.g. "Incorrect API key provided" instead of `{"error":{...}}`.
enum LLMErrorParsing {
    static func friendlyMessage(from data: Data, status: Int) -> String {
        let raw = String(data: data, encoding: .utf8) ?? ""
        let rawMessage = extractRawMessage(from: data) ?? raw

        if let actionable = actionableHint(for: status, message: rawMessage) {
            return actionable
        }

        if !rawMessage.isEmpty { return rawMessage }
        if !raw.isEmpty { return "HTTP \(status): " + raw.prefix(400) }
        return "HTTP \(status)"
    }

    /// Best-effort extraction of the provider's `message` field from any of
    /// the JSON shapes our supported backends use.
    private static func extractRawMessage(from data: Data) -> String? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let err = json["error"] as? [String: Any] {
            if let msg = err["message"] as? String, !msg.isEmpty { return msg }
            if let msg = err["type"] as? String, !msg.isEmpty { return msg }
        }
        if let msg = json["message"] as? String, !msg.isEmpty { return msg }
        return nil
    }

    /// Translate well-known failure modes into something a user can ACT on,
    /// instead of a wall of provider boilerplate. We deliberately match on
    /// substrings of the upstream message because the JSON shape & status
    /// codes drift between provider versions.
    private static func actionableHint(for status: Int, message: String) -> String? {
        let lower = message.lowercased()

        // --- 429 / quota / rate limits (before loose "API key" heuristics) ---
        // Gemini sends `quota_metric: ...free_tier_requests, limit: 0` once a
        // project has the free tier of a specific model effectively turned
        // off. The bare upstream text is incomprehensible — give the user a
        // path forward instead.
        let isQuota = status == 429
            || lower.contains("quota")
            || lower.contains("rate limit")
            || lower.contains("ratelimit")
            || lower.contains("resource_exhausted")
        if isQuota {
            // Gemini-specific: free-tier-zero is the single most common form
            // of "the moment I clicked Live it died" we see, so we name the
            // remedies inline.
            if lower.contains("free_tier") || lower.contains("free tier") || lower.contains("generativelanguage") {
                return "Your Google Gemini key is out of free-tier quota for this model. Either switch to a model that still has free quota (try gemini-3.8-flash) in Settings → AI Provider, or enable billing for this Google Cloud project at aistudio.google.com."
            }
            if lower.contains("anthropic") || lower.contains("claude") {
                return "Anthropic rate-limited this request. Wait a few seconds and click Retry, or switch to a different provider in Settings → AI Provider."
            }
            if lower.contains("openai") || lower.contains("insufficient_quota") {
                return "Your OpenAI key has no remaining quota. Check billing at platform.openai.com, or switch provider in Settings → AI Provider."
            }
            return "The AI provider rate-limited or out-of-quota'd this request. Try again in a moment, or switch provider in Settings → AI Provider."
        }

        // --- 401 / 403 / 400 auth (Gemini often returns 400/403 for bad keys) ---
        let mentionsBadKey = lower.contains("incorrect api key")
            || lower.contains("invalid api key")
            || lower.contains("api key not valid")
            || lower.contains("api_key_invalid")
            || lower.contains("api key invalid")
            || lower.contains("invalid api_key")
        let maybeKeyOn400 = status == 400 && (mentionsBadKey || lower.contains("permission_denied"))
        if status == 401 || status == 403 || mentionsBadKey || maybeKeyOn400 {
            return "Your API key was rejected. Open Zap Settings → AI Provider and paste a fresh key for the selected provider."
        }

        // --- model not found ---
        if status == 404 || lower.contains("model not found") || lower.contains("does not exist") || lower.contains("not_found_error") {
            return "The configured model id isn't valid for this provider. Pick a different model in Settings → AI Provider."
        }

        // --- payload too large (image too big) ---
        if status == 413 || lower.contains("too large") || lower.contains("request entity too large") {
            return "Screenshot was too large for the provider. Lower Quality in Settings → Capture and try again."
        }

        return nil
    }
}

/// One-shot retry helper for transient HTTP / network failures.
///
/// Cloud providers (OpenAI, Anthropic, Gemini, Groq) all surface
/// occasional 5xx, 408, and `URLError.timedOut` even on healthy
/// accounts — typically when the provider is hot-swapping a backend
/// or the user's wifi briefly drops. Bouncing up to the UI on the
/// first hiccup makes Zap feel flaky; one quick retry with backoff
/// resolves the vast majority without the user noticing.
///
/// We deliberately do NOT retry:
/// - 401 / 403 (auth) — the key is wrong, retrying won't help.
/// - 400 / 404 / 413 (request shape) — same.
/// - 429 (rate limit) — retrying immediately would just dig the
///   user further into their quota window.
/// - User-cancelled tasks (`CancellationError` / `URLError.cancelled`).
enum LLMRetry {
    static func perform<T>(maxAttempts: Int = 2,
                           backoff: Duration = .milliseconds(700),
                           _ work: @Sendable () async throws -> T) async throws -> T
    {
        var lastError: Error?
        for attempt in 0 ..< maxAttempts {
            do {
                return try await work()
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlErr as URLError where urlErr.code == .cancelled {
                throw urlErr
            } catch let urlErr as URLError where Self.isTransient(urlErr) {
                lastError = urlErr
                if attempt + 1 == maxAttempts { break }
                try? await Task.sleep(for: backoff * (attempt + 1))
            } catch let nsErr as NSError where Self.isTransientHTTPStatus(nsErr.code) {
                lastError = nsErr
                if attempt + 1 == maxAttempts { break }
                try? await Task.sleep(for: backoff * (attempt + 1))
            } catch {
                throw error
            }
        }
        throw lastError ?? URLError(.unknown)
    }

    /// 5xx + 408 are the canonical "try again in a sec" statuses for
    /// every cloud provider we ship. We deliberately omit 429 — see
    /// above.
    private static func isTransientHTTPStatus(_ code: Int) -> Bool {
        if code == 408 { return true }
        return (500 ... 599).contains(code)
    }

    private static func isTransient(_ err: URLError) -> Bool {
        switch err.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet,
             .dnsLookupFailed, .cannotConnectToHost, .cannotFindHost:
            return true
        default:
            return false
        }
    }
}

enum LLMImageEncoding {
    /// `NSImage.lockFocus` / `NSGraphicsContext` are main-thread-only; LLM
    /// providers call from async contexts, so we hop before resizing.
    static func jpegData(from image: NSImage, maxDimension: CGFloat) async -> Data? {
        await MainActor.run {
            let target = image.resized(maxDimension: maxDimension)
            guard let tiff = target.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff) else { return nil }
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        }
    }

    /// JPEG bytes and actual bitmap pixel dimensions after resize.
    /// Reports the real pixel width/height from the NSBitmapImageRep
    /// (not the NSImage point size) so the Gemini prompt matches the
    /// physical pixel grid the model sees in the JPEG.
    static func jpegDataAndPixelSize(from image: NSImage, maxDimension: CGFloat, compression: CGFloat = 0.92) async -> (data: Data, width: Int, height: Int)? {
        await MainActor.run {
            let target = image.resized(maxDimension: maxDimension)
            guard let tiff = target.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let data = rep.representation(using: .jpeg, properties: [.compressionFactor: compression]) else { return nil }
            let nw = max(1, rep.pixelsWide)
            let nh = max(1, rep.pixelsHigh)
            return (data, nw, nh)
        }
    }

}

private extension NSImage {
    func resized(maxDimension: CGFloat) -> NSImage {
        let w = size.width
        let h = size.height
        let scale = min(1, maxDimension / max(w, h))
        let nw = w * scale
        let nh = h * scale
        let img = NSImage(size: NSSize(width: nw, height: nh))
        img.lockFocus()
        defer { img.unlockFocus() }
        NSGraphicsContext.current?.imageInterpolation = .high
        draw(in: NSRect(x: 0, y: 0, width: nw, height: nh), from: NSRect(origin: .zero, size: size), operation: .copy, fraction: 1)
        return img
    }
}
