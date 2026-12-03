import Foundation

/// Waylo's backend, answered inside Zap: the planner, recovery, grounding and Q&A go
/// straight to Gemini with the user's key and Waylo's own prompts (WayloPrompts), and
/// the learned memories (plans, labels, picks, icon hashes) live on this Mac.
/// Assist mode (clicking for the user) is off: Zap teaches, the learner clicks.
final class WayloAPIClient {
    static let shared = WayloAPIClient()

    private let session: URLSession
    private let memory = WayloLocalMemory()
    /// The stronger model first: planning and pointing are where mistakes cost most.
    static let models = ["gemini-3.8-flash", "gemini-3.5-flash-lite"]

    private init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Plan

    func generatePlan(task: String, screenContext: String = "", sessionContext: String = "",
                      userContext: String = "") async throws -> GuidePlan {
        // A follow-up ("now make it bold") needs the live session, so it never comes from memory.
        let followUp = !sessionContext.isEmpty &&
            task.range(of: #"\b(this|that|these|those|it|its|again|also|now|same|previous|earlier)\b"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
        if !followUp, userContext.isEmpty, let remembered = memory.plan(for: task) {
            DebugLogger.log("PLAN", "remembered plan for '\(task)' — no AI call")
            return remembered
        }
        let text = try await gemini(system: WayloPrompts.desktopSystem,
                                    prompt: WayloPrompts.planUser(task: task, screenContext: screenContext,
                                                                  sessionContext: sessionContext, userContext: userContext),
                                    json: true, maxTokens: 5000, temperature: 0.3, thinkingBudget: 2048, timeout: 90)
        let data = Data(PlanParser.stripMarkdownFences(text).utf8)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let clarify = obj["clarify"] as? [String: Any],
           let prompt = clarify["prompt"] as? String, !prompt.isEmpty {
            throw APIError.clarify(prompt: prompt, options: (clarify["options"] as? [String]) ?? [])
        }
        return try PlanParser.parsePlan(from: data, fallbackTask: task)
    }

    func learnPlan(task: String, app: String, steps: [Step]) {
        memory.savePlan(GuidePlan(task: task, app: app.trimmingCharacters(in: .whitespaces), steps: steps), for: task)
    }

    func forgetPlan(task: String) {
        memory.forgetPlan(task)
    }

    // MARK: - Recovery

    func recover(screenshotBase64: String, imageWidth: Int, imageHeight: Int, task: String,
                 stepIndex: Int, totalSteps: Int, instruction: String, targetLabel: String,
                 userMessage: String = "") async throws -> RecoverResult {
        let text = try await gemini(system: WayloPrompts.recoverySystem,
                                    prompt: WayloPrompts.recoveryUser(task: task, stepIndex: stepIndex, totalSteps: totalSteps,
                                                                      instruction: instruction, targetLabel: targetLabel,
                                                                      userMessage: userMessage),
                                    imageBase64: screenshotBase64, json: true, maxTokens: 1800, temperature: 0.2)
        return PlanParser.parseRecover(from: Data(PlanParser.stripMarkdownFences(text).utf8))
    }

    // MARK: - Grounding

    /// Gemini object detection: a box on a 0-1000 scale as [xMin, yMin, xMax, yMax], with the
    /// containing group and a spoken hint for when the exact box is not trustworthy.
    func novaVision(imageBase64: String, targetLabel: String, stepInstruction: String,
                    ocrContext: String = "") async throws -> NovaVisionResponse {
        let text = try await gemini(system: nil,
                                    prompt: WayloPrompts.detection(targetLabel: targetLabel, stepInstruction: stepInstruction,
                                                                   ocrContext: String(ocrContext.prefix(1200))),
                                    imageBase64: imageBase64, json: false, maxTokens: WayloConfig.maxAccuracy ? 2000 : 1200,
                                    temperature: 0, thinkingBudget: WayloConfig.maxAccuracy ? 1024 : 0,
                                    timeout: WayloConfig.maxAccuracy ? 35 : 20)
        return Self.parseDetection(text, targetLabel: targetLabel)
    }

    static func parseDetection(_ text: String, targetLabel: String) -> NovaVisionResponse {
        var body = text
        if let fence = text.range(of: "```json"), let end = text.range(of: "```", range: fence.upperBound..<text.endIndex) {
            body = String(text[fence.upperBound..<end.lowerBound])
        } else if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            body = String(text[start...end])
        }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else {
            return NovaVisionResponse(found: false, bbox: nil, label: nil)
        }
        func box(_ any: Any?) -> [Double]? {
            guard let b = (any as? [NSNumber])?.map(\.doubleValue), b.count == 4,
                  b.allSatisfy({ $0 >= 0 && $0 <= 1000 }), b[0] < b[2], b[1] < b[3] else { return nil }
            return b
        }
        let container = box(obj["container"])
        let hint = String(((obj["hint"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard let first = (obj[targetLabel] as? [Any])?.first else {
            return NovaVisionResponse(found: false, bbox: nil, label: nil, container: container, hint: hint)
        }
        let dict = first as? [String: Any]
        guard let bbox = box(dict?["bbox"] ?? first) else {
            return NovaVisionResponse(found: false, bbox: nil, label: nil, container: container, hint: hint)
        }
        let confidence = (dict?["confidence"] as? NSNumber)?.doubleValue
        return NovaVisionResponse(found: true, bbox: bbox, label: targetLabel, confidence: confidence,
                                  container: container, hint: hint)
    }

    /// Set-of-mark choice: which numbered badge on the screenshot is the target (0 = none).
    func pickElement(imageBase64: String, target: String, stepInstruction: String, count: Int) async -> Int {
        guard count > 0, let text = try? await gemini(system: nil,
                                                       prompt: WayloPrompts.pick(target: target, stepInstruction: stepInstruction, count: count),
                                                       imageBase64: imageBase64, json: false, maxTokens: 300, temperature: 0,
                                                       thinkingBudget: 256, timeout: 30),
              let match = text.range(of: #"-?\d+"#, options: .regularExpression),
              let id = Int(text[match]), (1...min(40, count)).contains(id) else { return 0 }
        return id
    }

    // MARK: - Q&A

    func askScreen(question: String, imageBase64: String, appName: String) async throws -> String {
        try await gemini(system: WayloPrompts.screenQASystem(appName: appName), prompt: "Question: \(question)",
                         imageBase64: imageBase64, json: false, maxTokens: 400, temperature: 0.3, thinkingBudget: 0)
    }

    func askConcept(question: String, appName: String) async throws -> String {
        try await gemini(system: WayloPrompts.conceptSystem(appName: appName), prompt: question,
                         json: false, maxTokens: 200, temperature: 0.3, thinkingBudget: 0, timeout: 20)
    }

    // MARK: - Local memories

    func lookupLabel(appName: String, stepDescription: String) async -> String? {
        memory.label(app: appName, step: stepDescription)
    }

    func storeLabel(appName: String, stepDescription: String, axLabel: String) {
        guard !appName.isEmpty, !stepDescription.isEmpty, !axLabel.isEmpty else { return }
        memory.saveLabel(axLabel, app: appName, step: stepDescription)
    }

    func storePick(app: String, stepKey: String, relX: Double, relY: Double) {
        guard !app.isEmpty, !stepKey.isEmpty else { return }
        memory.savePick(app: app, stepKey: stepKey, x: relX, y: relY)
    }

    func lookupPick(app: String, stepKey: String) async -> (relX: Double, relY: Double)? {
        memory.pick(app: app, stepKey: stepKey)
    }

    func storeIconHash(app: String, concept: String, hash: String) {
        guard !app.isEmpty, !concept.isEmpty, !hash.isEmpty else { return }
        memory.saveIconHash(hash, app: app, concept: concept)
    }

    func syncIconHashes() async -> [(app: String, concept: String, hashes: [String])] {
        memory.iconHashes()
    }

    // MARK: - Backend-only features, off in Zap

    struct Curriculum: Decodable {
        struct Lesson: Decodable { let title: String; let task: String }
        let id: String
        let displayName: String
        let description: String
        let lessons: [Lesson]
    }

    func fetchCurriculum(for skill: String) async -> Curriculum? { nil }

    struct AgentAction: Decodable {
        let act: String
        let id: Int?
        let text: String?
        let submit: Bool?
        let combo: String?
        let path: [String]?
        let name: String?
        let direction: String?
        let seconds: Double?
        let summary: String?
        let question: String?
        let say: String?
        let confirm: Bool?
        let x: Int?
        let y: Int?
    }

    private static let teachOnly = APIError.serverMessage("Zap shows you each step; it doesn't click for you.")

    func agentAct(task: String, appName: String, context: String,
                  elements: [[String: Any]], history: [String]) async throws -> AgentAction { throw Self.teachOnly }

    func agentActComputer(task: String, appName: String, imageBase64: String,
                          history: [String]) async throws -> AgentAction { throw Self.teachOnly }

    func agentActVision(task: String, appName: String, imageBase64: String,
                        marks: [[String: Any]], history: [String]) async throws -> AgentAction { throw Self.teachOnly }

    func visionFallback(screenshotBase64: String, task: String, stepIndex: Int, totalSteps: Int,
                        findDescription: String, imageWidth: Int, imageHeight: Int) async throws -> VisionFallbackResponse {
        throw APIError.serverError
    }

    func detectElements(imageBase64: String, targetLabel: String, stepInstruction: String,
                        screenRegion: String) async throws -> YOLODetectResponse {
        throw APIError.serverError // no YOLO service; the cascade moves on to Gemini grounding
    }

    func resolveSpotifyURI(query: String) async -> String? { nil }
    func addIconConcept(name: String) {}
    func fetchConfig() async -> [String: Any]? { nil }

    struct UsageStatus {
        let plan: String
        let used: Int
        let limit: Int
        let allowed: Bool
        let remaining: Int
        var isPaid: Bool { plan == "paid" }
        var isDeveloper: Bool { plan == "developer" }
    }

    /// The learner's own Gemini key pays for every call, so there is no task limit.
    func fetchStatus(email: String) async -> UsageStatus? {
        UsageStatus(plan: "developer", used: 0, limit: .max, allowed: true, remaining: .max)
    }

    func fetchTTS(text: String, language: String) async -> Data? { nil }
    func register(email: String, name: String = "", source: String = "app") {}
    func uploadIconReference(label: String, imageBase64: String) {}
    @discardableResult
    func uploadIconReferenceResult(label: String, imageBase64: String) async -> Bool { false }

    static let sessionID = UUID().uuidString

    func reportDetectionEvent(source: String, task: String, stepNumber: Int, findDescription: String,
                              elementType: String = "", screenRegion: String = "", appName: String = "",
                              layerReached: Int = -1, chosenBox: [String: Any]? = nil,
                              correctedTarget: [String: Any]? = nil, screenshotBase64: String? = nil,
                              screenWidth: Int = 0, screenHeight: Int = 0) {}

    func saveGuide(task: String, steps: [Step]) async throws -> SavedGuide { throw APIError.serverError }

    // MARK: - Gemini

    private func gemini(system: String?, prompt: String, imageBase64: String? = nil, json: Bool,
                        maxTokens: Int, temperature: Double, thinkingBudget: Int? = nil,
                        timeout: TimeInterval = 30) async throws -> String {
        let key = AppSettings.normalizeSingleLineSecret(await AppSettings.shared.snapshot().apiKey(for: .gemini) ?? "")
        guard !key.isEmpty else { throw APIError.serverMessage("Add your Gemini API key in Settings → AI Provider.") }
        var parts: [[String: Any]] = [["text": prompt]]
        if let imageBase64 {
            // PNG base64 starts with "iVBOR"; everything else the engine sends is JPEG.
            let mime = imageBase64.hasPrefix("iVBOR") ? "image/png" : "image/jpeg"
            parts.append(["inlineData": ["mimeType": mime, "data": imageBase64]])
        }
        var config: [String: Any] = ["temperature": temperature, "maxOutputTokens": maxTokens]
        if json { config["responseMimeType"] = "application/json" }
        var body: [String: Any] = ["contents": [["role": "user", "parts": parts]], "generationConfig": config]
        if let system { body["systemInstruction"] = ["parts": [["text": system]]] }

        var lastError: Error = APIError.serverError
        for model in Self.models {
            for withThinking in thinkingBudget == nil ? [false] : [true, false] {
                var attempt = body
                if withThinking, let thinkingBudget {
                    var cfg = config
                    cfg["thinkingConfig"] = ["thinkingBudget": thinkingBudget]
                    attempt["generationConfig"] = cfg
                }
                var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
                request.timeoutInterval = timeout
                request.httpBody = try JSONSerialization.data(withJSONObject: attempt)
                do {
                    let (data, response) = try await session.data(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 400, withThinking, String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains("thinking") {
                        continue // this model rejects a thinking budget: ask again without it
                    }
                    guard (200..<300).contains(status) else {
                        lastError = APIError.serverMessage(LLMErrorParsing.friendlyMessage(from: data, status: status))
                        if status == 401 || status == 403 { throw lastError } // a bad key fails on every model
                        break
                    }
                    let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                    let content = (root?["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any]
                    let text = ((content?["parts"] as? [[String: Any]]) ?? [])
                        .filter { ($0["thought"] as? Bool) != true }
                        .compactMap { $0["text"] as? String }.joined()
                    if !text.isEmpty { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    break
                } catch let error as APIError {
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

/// Plans, labels, picks and icon hashes learned on this Mac, in one JSON file.
final class WayloLocalMemory: @unchecked Sendable {
    private struct Store: Codable {
        var plans: [String: GuidePlan] = [:]
        var labels: [String: String] = [:]
        var picks: [String: [Double]] = [:]
        var icons: [String: [String]] = [:]
    }

    private let lock = NSLock()
    private var store = Store()
    private let file: URL

    init(folder: URL? = nil) {
        let dir = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZapGuide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("memory.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Store.self, from: data) {
            store = saved
        }
    }

    static func taskKey(_ task: String) -> String {
        task.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func plan(for task: String) -> GuidePlan? { read { $0.plans[Self.taskKey(task)] } }
    func savePlan(_ plan: GuidePlan, for task: String) { write { $0.plans[Self.taskKey(task)] = plan } }
    func forgetPlan(_ task: String) { write { $0.plans[Self.taskKey(task)] = nil } }

    func label(app: String, step: String) -> String? { read { $0.labels["\(app)|\(step)"] } }
    func saveLabel(_ label: String, app: String, step: String) { write { $0.labels["\(app)|\(step)"] = label } }

    func pick(app: String, stepKey: String) -> (relX: Double, relY: Double)? {
        read { s in s.picks["\(app)|\(stepKey)"].flatMap { $0.count == 2 ? ($0[0], $0[1]) : nil } }
    }
    func savePick(app: String, stepKey: String, x: Double, y: Double) { write { $0.picks["\(app)|\(stepKey)"] = [x, y] } }

    func saveIconHash(_ hash: String, app: String, concept: String) {
        write { s in
            let key = "\(app)|\(concept)"
            if !(s.icons[key] ?? []).contains(hash) { s.icons[key, default: []].append(hash) }
        }
    }

    func iconHashes() -> [(app: String, concept: String, hashes: [String])] {
        read { s in
            s.icons.compactMap { key, hashes in
                let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
                return parts.count == 2 ? (parts[0], parts[1], hashes) : nil
            }
        }
    }

    private func read<T>(_ body: (Store) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body(store)
    }

    private func write(_ body: (inout Store) -> Void) {
        lock.lock()
        body(&store)
        let data = try? JSONEncoder().encode(store)
        lock.unlock()
        if let data { try? data.write(to: file, options: .atomic) }
    }
}

struct RecoverResult {
    let visibleLabel: String
    let updatedInstruction: String
    let replan: Bool
    let steps: [Step]
    let scrollDirection: String   // "up" | "down" | "left" | "right" | ""
}

struct NovaVisionResponse {
    let found: Bool
    let bbox: [Double]?   // [xMin, yMin, xMax, yMax] on a 0–1000 scale
    let label: String?
    var confidence: Double? = nil
    var container: [Double]? = nil
    var hint: String = ""
}

struct VisionFallbackResponse: Codable {
    let elementFound: Bool
    let x: Double?
    let y: Double?
    let confidence: Double?
    let updatedFindDescription: String
    let instruction: String
    let reasoning: String
}

struct SavedGuide: Codable {
    let id: String
    let url: String
}

enum APIError: Error, LocalizedError {
    case invalidURL
    case serverError
    case serverMessage(String)
    case decodingError
    case clarify(prompt: String, options: [String])

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "The request URL is invalid."
        case .serverError: return "Gemini returned an error."
        case .serverMessage(let detail): return detail
        case .decodingError: return "Could not read Gemini's reply."
        case .clarify(let prompt, _): return prompt
        }
    }
}
