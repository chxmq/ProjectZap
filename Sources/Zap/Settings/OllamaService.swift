import Foundation

/// Helpers for talking to Ollama's *native* HTTP API (`/api/...`), used by
/// the Settings UI to detect installation, list installed models, and pull
/// new ones with progress.
struct OllamaService {
    /// Base URL without trailing `/v1`. Read from `AppSettings.ollamaBaseURL`.
    let baseURL: URL

    init?(baseString: String) {
        let trimmed = baseString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        self.baseURL = url
    }

    // MARK: - /api/version

    /// Pings Ollama. Returns the running daemon's version string
    /// ("0.12.7"). Throws if Ollama is unreachable.
    func version() async throws -> String {
        let url = baseURL.appendingPathComponent("api/version")
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw NSError(domain: "Ollama", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Ollama is not responding at \(baseURL.absoluteString). Is the daemon running?",
            ])
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["version"] as? String) ?? ""
    }

    // MARK: - /api/tags

    struct InstalledModel: Hashable, Identifiable {
        let name: String          // e.g. "qwen3.5:9b"
        let sizeBytes: Int64      // on-disk size
        /// Whether Ollama lists "vision" for it; nil when this Ollama does not report capabilities.
        var seesImages: Bool?
        var id: String { name }
        var humanSize: String {
            ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
        }
    }

    /// Lists every model the user has pulled locally.
    func tags() async throws -> [InstalledModel] {
        let url = baseURL.appendingPathComponent("api/tags")
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw NSError(domain: "Ollama", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Could not list installed models.",
            ])
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let models = json?["models"] as? [[String: Any]] ?? []
        var installed = models.compactMap { dict -> InstalledModel? in
            guard let name = dict["name"] as? String else { return nil }
            return InstalledModel(name: name, sizeBytes: Self.int64(from: dict["size"]) ?? 0)
        }
        for i in installed.indices { installed[i].seesImages = try? await seesImages(installed[i].name) }
        return installed
    }

    // MARK: - /api/show

    /// Zap works from screenshots, so a model must take images. Nil when Ollama does not say.
    func seesImages(_ model: String, session: URLSession = .shared) async throws -> Bool? {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/show"))
        req.httpMethod = "POST"
        req.timeoutInterval = 4
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": model])
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else { return nil }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["capabilities"] as? [String]).map { $0.contains("vision") }
    }

    /// Best-effort `Any → Int64`. JSONSerialization always produces
    /// `NSNumber`, but the literal type bridges to whichever Swift
    /// integer type is closest, so a hard `as? Int64` cast misses the
    /// payload most of the time.
    fileprivate static func int64(from any: Any?) -> Int64? {
        if let n = any as? NSNumber { return n.int64Value }
        if let i = any as? Int { return Int64(i) }
        if let i = any as? Int64 { return i }
        return nil
    }

    // MARK: - /api/pull (streaming)

    /// One status event from the streaming `/api/pull` endpoint. Multiple
    /// of these arrive over the lifetime of a download.
    struct PullProgress {
        /// Free-form status string from Ollama, e.g. "pulling manifest",
        /// "pulling abc123…", "verifying sha256 digest", "success".
        let status: String
        /// Bytes already downloaded for the current layer.
        let completed: Int64?
        /// Total bytes for the current layer.
        let total: Int64?
        /// `true` once Ollama has reported completion.
        let isDone: Bool

        /// 0…1 progress fraction for the current layer, if reported.
        var fraction: Double? {
            guard let total, total > 0, let completed else { return nil }
            return min(1.0, max(0.0, Double(completed) / Double(total)))
        }
    }

    /// Streams `/api/pull` for the given model. Each yielded event is a
    /// snapshot of progress; UIs can throttle / dedupe as needed.
    ///
    /// The async stream finishes either on `success` from Ollama or when
    /// the underlying request errors out.
    func pull(model: String) -> AsyncThrowingStream<PullProgress, Error> {
        let baseURL = self.baseURL
        return AsyncThrowingStream { continuation in
            let task = Task {
                let url = baseURL.appendingPathComponent("api/pull")
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 60 * 60  // model downloads can be very long
                req.addValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: [
                    "name": model,
                    "stream": true,
                ])

                do {
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    guard let http = resp as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
                        throw NSError(domain: "Ollama", code: -1, userInfo: [
                            NSLocalizedDescriptionKey: "Ollama refused the pull request.",
                        ])
                    }

                    // Ollama emits one JSON object per line.
                    for try await line in bytes.lines {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty,
                              let data = trimmed.data(using: .utf8),
                              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                        else { continue }

                        if let err = dict["error"] as? String {
                            throw NSError(domain: "Ollama", code: -1, userInfo: [
                                NSLocalizedDescriptionKey: err,
                            ])
                        }

                        let status = (dict["status"] as? String) ?? ""
                        // JSONSerialization decodes JSON numbers as
                        // NSNumber; bridging straight to Int64 fails for
                        // anything that wasn't originally typed as Int64,
                        // which made the progress bar permanently
                        // indeterminate. Pull through NSNumber so we get
                        // the right value regardless of the literal shape.
                        let completed = Self.int64(from: dict["completed"])
                        let total = Self.int64(from: dict["total"])
                        let isDone = status.lowercased().contains("success")

                        continuation.yield(PullProgress(
                            status: status,
                            completed: completed,
                            total: total,
                            isDone: isDone
                        ))
                        if isDone { break }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
