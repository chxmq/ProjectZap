import Foundation

/// One Live Guide step — normalized coords match the attached screenshot bitmap (after resize).
struct LiveGuideStepResult: Sendable {
    let instruction: String
    let done: Bool
    let xNorm: Double
    let yNorm: Double
    let radiusNorm: Double?
    let confidence: Double?
}

enum LiveGuideGeminiClient {
    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }

    private static let fallbackModels = [
        "gemini-3.5-flash-lite",
        "gemini-3.8-flash",
    ]

    /// Shared prompt builder used by both the direct Gemini flow and
    /// provider-agnostic Live Guide step providers.
    static func guidancePrompt(
        goal: String,
        priorStepSummaries: [String],
        imagePixelWidth: Int,
        imagePixelHeight: Int,
        singleMonitorCapture: Bool,
        priorStepsCompleted: Int,
        accessibilityElementMap: String = ""
    ) -> String {
        let recent = Array(priorStepSummaries.suffix(3))
        let historyBlock: String = {
            guard !recent.isEmpty else { return "" }
            let lines = recent.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            return "Prior steps (short summaries only — verify everything against THIS image; dialogs may have closed or focus changed):\n\(lines)\n\n"
        }()

        let depthLine: String = {
            guard priorStepsCompleted > 0 else { return "" }
            return "Session depth: \(priorStepsCompleted) step(s) already taken. Choose the **next** single action from what is **visible now** only — do not hallucinate controls from memory.\n\n"
        }()

        let dimLine: String = {
            if singleMonitorCapture {
                return "The image is ONE monitor only (\(imagePixelWidth)×\(imagePixelHeight) px), aligned with the display when captured. Normalized coords MUST refer only to this bitmap: (0,0) is the top-left of this image; (1,1) is the bottom-right.\n\n"
            }
            return "The image is exactly \(imagePixelWidth)×\(imagePixelHeight) pixels. Normalized coords MUST be computed against these dimensions.\n\n"
        }()

        let axBlock: String = {
            if accessibilityElementMap.isEmpty { return "" }
            return "\n\(accessibilityElementMap)\n\n"
        }()

        return """
        \(historyBlock)\(depthLine)\(dimLine)Goal: \(goal)
        \(axBlock)
        Analyze the screenshot and output the SINGLE next UI action the user should take to progress toward the goal.

        COORDINATE RULES (critical — follow precisely):
        1. The attached image is exactly \(imagePixelWidth)×\(imagePixelHeight) pixels.
        2. If a DETECTED UI ELEMENT list is provided above and the target matches one of those elements, you MUST use its exact xNorm/yNorm values — these come from the OS accessibility system and are pixel-perfect.
        3. Only estimate coordinates visually from the image if NO element in the list matches the target.
        4. "target.xNorm" = horizontal fraction (0=left edge, 1=right edge). "target.yNorm" = vertical fraction (0=top edge, 1=bottom edge).
        5. Sanity check: LEFT half → xNorm < 0.5, RIGHT half → xNorm > 0.5. TOP half → yNorm < 0.5, BOTTOM half → yNorm > 0.5.

        TARGET RULES:
        - Land the highlight on the **interactable** control (button, link, menu item, text field, checkbox, tab, icon).
        - When several similar elements exist, pick the one that **best advances the goal**; prefer the foreground / focused window.
        - "radiusNorm" = ring size as fraction of min(imageWidth, imageHeight): ~0.03 for tiny icons, ~0.045 for normal buttons, ~0.07 for large targets.

        INSTRUCTION RULES:
        - "instruction": one short imperative sentence; quote the **exact visible label text** (e.g. 'Click the "Save" button').
        - Speak to the user in simple, friendly language as if guiding someone who is not tech-savvy. Use short sentences.
        - If the goal is already fully achieved, set "done":true, give a brief confirmation, target center of screen.

        Reply ONLY with valid JSON: {"instruction":string,"done":boolean,"target":{"xNorm":number,"yNorm":number},"radiusNorm"?:number,"confidence"?:number}
        """
    }

    static func parseJson(_ text: String) -> LiveGuideStepResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let unfenced = trimmed
            .replacingOccurrences(of: #"^```(?:json)?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*```$"#, with: "", options: [.regularExpression])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = unfenced.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let instruction = obj["instruction"] as? String ?? ""
        let done = obj["done"] as? Bool ?? false
        guard let target = obj["target"] as? [String: Any],
              let xNorm = doubleValue(target["xNorm"]),
              let yNorm = doubleValue(target["yNorm"]) else { return nil }
        if instruction.isEmpty { return nil }
        let clampedX = max(0, min(1, xNorm))
        let clampedY = max(0, min(1, yNorm))
        let radiusNorm = doubleValue(obj["radiusNorm"])
        let confidence = doubleValue(obj["confidence"])
        return LiveGuideStepResult(
            instruction: instruction,
            done: done,
            xNorm: clampedX,
            yNorm: clampedY,
            radiusNorm: radiusNorm,
            confidence: confidence
        )
    }

    static func fetchNextStep(
        apiKey: String,
        preferredModel: String?,
        goal: String,
        priorStepSummaries: [String],
        jpegBase64: String,
        imagePixelWidth: Int,
        imagePixelHeight: Int,
        singleMonitorCapture: Bool,
        priorStepsCompleted: Int,
        accessibilityElementMap: String = ""
    ) async throws -> LiveGuideStepResult {
        let trimmedKey = AppSettings.normalizeSingleLineSecret(apiKey)
        if trimmedKey.isEmpty {
            throw NSError(domain: "Zap", code: 70, userInfo: [NSLocalizedDescriptionKey: "Add a Google Gemini API key in Settings."])
        }

        var models = fallbackModels
        if let p = preferredModel?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
            models = [p] + fallbackModels.filter { $0 != p }
        }

        let prompt = guidancePrompt(
            goal: goal,
            priorStepSummaries: priorStepSummaries,
            imagePixelWidth: imagePixelWidth,
            imagePixelHeight: imagePixelHeight,
            singleMonitorCapture: singleMonitorCapture,
            priorStepsCompleted: priorStepsCompleted,
            accessibilityElementMap: accessibilityElementMap
        )

        var parts: [[String: Any]] = []
        parts.append(["text": prompt])
        parts.append([
            "inlineData": [
                "mimeType": "image/jpeg",
                "data": jpegBase64,
            ],
        ])

        let generationConfig: [String: Any] = [
            "temperature": 0.06,
            "maxOutputTokens": 2048,
            "responseMimeType": "application/json",
        ]

        let body: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": parts,
                ],
            ],
            "generationConfig": generationConfig,
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: body)
        var lastError: Error?

        for model in models {
            let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.addValue("application/json", forHTTPHeaderField: "Content-Type")
            req.addValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
            req.httpBody = bodyData
            req.timeoutInterval = 90

            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse else {
                    throw NSError(domain: "Zap", code: 71, userInfo: [NSLocalizedDescriptionKey: "Invalid response from Gemini."])
                }
                guard (200 ..< 300).contains(http.statusCode) else {
                    let msg = LLMErrorParsing.friendlyMessage(from: data, status: http.statusCode)
                    throw NSError(domain: "Gemini", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
                }
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let candidates = json?["candidates"] as? [[String: Any]] ?? []
                let first = candidates.first
                let content = first?["content"] as? [String: Any]
                let respParts = content?["parts"] as? [[String: Any]] ?? []
                let text = respParts.compactMap { $0["text"] as? String }.joined()
                if let parsed = parseJson(text) {
                    return parsed
                }
                lastError = NSError(domain: "Zap", code: 72, userInfo: [NSLocalizedDescriptionKey: "Gemini returned JSON that could not be parsed."])
            } catch {
                lastError = error
            }
        }

        throw lastError ?? NSError(domain: "Zap", code: 73, userInfo: [NSLocalizedDescriptionKey: "Live Guide request failed."])
    }
}
