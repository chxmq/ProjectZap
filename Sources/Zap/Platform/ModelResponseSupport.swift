import AppKit
import Foundation

/// Shared by every model call: readable error messages and screenshot encoding.
enum LLMErrorParsing {
    static func friendlyMessage(from data: Data, status: Int, provider: LLMBackend) -> String {
        let raw = String(data: data, encoding: .utf8) ?? ""
        let rawMessage = extractRawMessage(from: data) ?? raw

        if let actionable = actionableHint(for: status, message: rawMessage, provider: provider) {
            return actionable
        }

        if !rawMessage.isEmpty { return rawMessage }
        if !raw.isEmpty { return "HTTP \(status): " + raw.prefix(400) }
        return "HTTP \(status)"
    }

    /// Best-effort extraction of the `message` field from an error body.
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
    /// instead of a wall of API boilerplate. We deliberately match on
    /// substrings of the upstream message because the JSON shape & status
    /// codes drift between API versions.
    static func actionableHint(for status: Int, message: String, provider: LLMBackend) -> String? {
        let lower = message.lowercased()
        let name = provider.displayName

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
            // A free tier switched off for a model is the most common failure, so name the remedies inline.
            if provider == .gemini, lower.contains("free_tier") || lower.contains("free tier") || lower.contains("generativelanguage") {
                return "Your Google Gemini key is out of free-tier quota for this model. Either switch to a model that still has free quota (try gemini-3.8-flash) in Settings → AI Provider, or enable billing for this Google Cloud project at aistudio.google.com."
            }
            return "\(name) rate-limited this request. Try again in a moment."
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
            return "\(name) rejected your API key. Open Zap Settings → AI Provider and paste your full \(name) key again."
        }

        // --- model not found ---
        if status == 404 || lower.contains("model not found") || lower.contains("does not exist") || lower.contains("not_found_error") {
            return "The configured model id isn't valid for this provider. Pick a different model in Settings → AI Provider."
        }

        // --- payload too large (image too big) ---
        if status == 413 || lower.contains("too large") || lower.contains("request entity too large") {
            return "The screenshot was too large for \(name)."
        }

        return nil
    }
}

/// Downscales a screenshot to JPEG for a model request.
enum LLMImageEncoding {
    /// `NSImage.lockFocus` / `NSGraphicsContext` are main-thread-only; Gemini
    /// calls run in async contexts, so we hop before resizing.
    static func jpegData(from image: NSImage, maxDimension: CGFloat) async -> Data? {
        await MainActor.run {
            let target = image.resized(maxDimension: maxDimension)
            guard let tiff = target.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff) else { return nil }
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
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
