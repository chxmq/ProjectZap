import Foundation

/// The guide's planner, recovery, grounding and set-of-mark picking go to the provider chosen in
/// Settings (ModelClient) with the prompts in GuidePrompts; the learned memories
/// (plans, labels, picks, icon hashes) live on this Mac.
final class GuideClient {
    static let shared = GuideClient()

    private let memory = GuideMemory()

    private init() {}

    // MARK: - Plan

    /// The last plan request's task and screen context, kept for an eval plan fixture.
    /// Main-actor: generatePlan runs off it while GuidanceEngine reads this on it.
    @MainActor private(set) var lastPlanContext: (task: String, screenContext: String)?

    /// `useMemory: false` always asks the model (the eval scores the model, not this Mac's memory).
    func generatePlan(task: String, screenContext: String = "", sessionContext: String = "",
                      useMemory: Bool = true) async throws -> GuidePlan {
        await MainActor.run { lastPlanContext = (task, screenContext) }
        // A follow-up ("now make it bold") needs the live session, so it never comes from memory.
        let followUp = !sessionContext.isEmpty &&
            task.range(of: #"\b(this|that|these|those|it|its|again|also|now|same|previous|earlier)\b"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
        if useMemory, !followUp, let remembered = memory.plan(for: task) {
            DebugLogger.log("PLAN", "remembered plan (\(task.count)-char task) — no AI call")
            return remembered
        }
        let text = try await generate(.plan, system: GuidePrompts.desktopSystem,
                                      prompt: GuidePrompts.planUser(task: task, screenContext: screenContext,
                                                                    sessionContext: sessionContext, userContext: ""),
                                      json: true)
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

    func forgetAllPlans() { memory.forgetAllPlans() }

    // MARK: - Recovery

    func recover(screenshotBase64: String, imageWidth: Int, imageHeight: Int, task: String,
                 stepIndex: Int, totalSteps: Int, instruction: String, targetLabel: String,
                 userMessage: String = "") async throws -> RecoverResult {
        let text = try await generate(.recover, system: GuidePrompts.recoverySystem,
                                      prompt: GuidePrompts.recoveryUser(task: task, stepIndex: stepIndex, totalSteps: totalSteps,
                                                                        instruction: instruction, targetLabel: targetLabel,
                                                                        userMessage: userMessage),
                                      imageBase64: screenshotBase64, json: true)
        return PlanParser.parseRecover(from: Data(PlanParser.stripMarkdownFences(text).utf8))
    }

    // MARK: - Grounding

    /// Gemini object detection: a box on a 0-1000 scale as [xMin, yMin, xMax, yMax], with the
    /// containing group and a spoken hint for when the exact box is not trustworthy.
    func visionBox(imageBase64: String, targetLabel: String, stepInstruction: String,
                    ocrContext: String = "") async throws -> VisionBoxResponse {
        // Claude points in pixels of the image it sees; the others use the 0–1000 grid.
        let pixels = await ModelClient.route().provider.groundsInPixels ? ModelClient.pixelSize(ofBase64: imageBase64) : nil
        let text = try await generate(.ground, system: nil,
                                      prompt: GuidePrompts.detection(targetLabel: targetLabel, stepInstruction: stepInstruction,
                                                                     ocrContext: String(ocrContext.prefix(1200)), pixelSize: pixels),
                                      imageBase64: imageBase64, json: false)
        return Self.parseDetection(text, targetLabel: targetLabel, pixelSize: pixels)
    }

    /// `pixelSize` set: boxes came back in pixels of that image and are moved onto the 0–1000 grid.
    static func parseDetection(_ text: String, targetLabel: String, pixelSize: CGSize? = nil) -> VisionBoxResponse {
        var body = text
        if let fence = text.range(of: "```json"), let end = text.range(of: "```", range: fence.upperBound..<text.endIndex) {
            body = String(text[fence.upperBound..<end.lowerBound])
        } else if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            body = String(text[start...end])
        }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else {
            return VisionBoxResponse(found: false, bbox: nil, label: nil)
        }
        func box(_ any: Any?) -> [Double]? {
            guard var b = (any as? [NSNumber])?.map(\.doubleValue), b.count == 4 else { return nil }
            if let size = pixelSize {
                b = [b[0] / size.width, b[1] / size.height, b[2] / size.width, b[3] / size.height]
                    .map { min(max($0 * 1000, 0), 1000) }
            }
            guard b.allSatisfy({ $0 >= 0 && $0 <= 1000 }), b[0] < b[2], b[1] < b[3] else { return nil }
            return b
        }
        let container = box(obj["container"])
        let hint = String(((obj["hint"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        // Models often trim, re-case or re-escape a long label key: then any other list of boxes is the target.
        let key = obj[targetLabel] != nil ? targetLabel : obj.keys.sorted().first {
            !["container", "hint", "confidence"].contains($0) && (obj[$0] is [[String: Any]] || obj[$0] is [[NSNumber]])
        }
        guard let key, let first = (obj[key] as? [Any])?.first else {
            return VisionBoxResponse(found: false, bbox: nil, label: nil, container: container, hint: hint)
        }
        let dict = first as? [String: Any]
        guard let bbox = box(dict?["bbox"] ?? first) else {
            return VisionBoxResponse(found: false, bbox: nil, label: nil, container: container, hint: hint)
        }
        let confidence = (dict?["confidence"] as? NSNumber)?.doubleValue
        return VisionBoxResponse(found: true, bbox: bbox, label: targetLabel, confidence: confidence,
                                  container: container, hint: hint)
    }

    /// Set-of-mark choice: which numbered badge on the screenshot is the target (0 = none).
    func pickElement(imageBase64: String, target: String, stepInstruction: String, count: Int) async -> Int {
        guard count > 0, let text = try? await generate(.pick, system: nil,
                                                       prompt: GuidePrompts.pick(target: target, stepInstruction: stepInstruction, count: count),
                                                       imageBase64: imageBase64, json: false),
              let match = text.range(of: #"-?\d+"#, options: .regularExpression),
              let id = Int(text[match]), (1...min(40, count)).contains(id) else { return 0 }
        return id
    }

    // MARK: - Local memories

    func lookupLabel(appName: String, stepDescription: String) async -> String? {
        memory.label(app: appName, step: stepDescription)
    }

    func storeLabel(appName: String, stepDescription: String, axLabel: String) {
        guard !appName.isEmpty, !stepDescription.isEmpty, !axLabel.isEmpty else { return }
        memory.saveLabel(axLabel, app: appName, step: stepDescription)
    }

    // MARK: - Model calls

    /// One guide call through the shared client, on the provider chosen in Settings.
    private func generate(_ job: ModelJob, system: String?, prompt: String, imageBase64: String? = nil,
                          json: Bool) async throws -> String {
        // PNG base64 starts with "iVBOR"; everything else the engine sends is JPEG.
        let images = imageBase64.map { [ModelRequest.Image(base64: $0, mimeType: $0.hasPrefix("iVBOR") ? "image/png" : "image/jpeg")] } ?? []
        do {
            return try await ModelClient.generate(ModelRequest(system: system, prompt: prompt, images: images, json: json), job: job)
        } catch let error as ZapError {
            throw APIError.serverMessage(error.errorDescription ?? "The model returned an error.")
        }
    }
}

/// Plans and labels learned on this Mac, in one JSON file (picks live in PickMemory).
final class GuideMemory: @unchecked Sendable {
    private struct Store: Codable {
        var plans: [String: GuidePlan] = [:]
        var labels: [String: String] = [:]
        var planRules: Int? = GuideMemory.planRules
    }

    /// Bumped when the planner's rules change in a way old plans break: rules 2 point at named
    /// items ("Sai") instead of advancing on any click, so plans learned before are not replayed.
    static let planRules = 2

    private let lock = NSLock()
    private var store = Store()
    private let file: URL

    init(folder: URL? = nil) {
        // A test run (GuideClient.shared included) must never read or move the learner's memory.json.
        let base = NSClassFromString("XCTestCase") != nil ? FileManager.default.temporaryDirectory
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = folder ?? base.appendingPathComponent("ZapGuide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("memory.json")
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode(Store.self, from: data) {
            store = saved
            if saved.planRules != Self.planRules { store.plans = [:]; store.planRules = Self.planRules }
        } else {
            // Keep the unreadable file aside so no save can erase it, and keep the labels
            // (only plans hold Steps, the part that breaks when its shape changes).
            try? FileManager.default.moveItem(at: file, to: dir.appendingPathComponent("memory.json.bad-\(Int(Date().timeIntervalSince1970))"))
            struct Kept: Decodable { var labels: [String: String]? }
            guard let kept = try? JSONDecoder().decode(Kept.self, from: data) else { return }
            store.labels = kept.labels ?? [:]
            write { _ in }  // save them now, or the next launch finds no memory.json
        }
    }

    static func taskKey(_ task: String) -> String {
        task.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Past these counts entries go on save, so the file can't grow forever.
    static let planCap = 200
    static let labelCap = 2000

    func plan(for task: String) -> GuidePlan? { read { $0.plans[Self.taskKey(task)] } }
    func savePlan(_ plan: GuidePlan, for task: String) {
        let key = Self.taskKey(task)
        write { $0.plans[key] = plan; Self.trim(&$0.plans, to: Self.planCap, keeping: key) }
    }
    func forgetPlan(_ task: String) { write { $0.plans[Self.taskKey(task)] = nil } }
    /// Labels stay: they are keyed by app and step, not by the task the user typed.
    func forgetAllPlans() { write { $0.plans = [:] } }

    func label(app: String, step: String) -> String? { read { $0.labels["\(app)|\(step)"] } }
    func saveLabel(_ label: String, app: String, step: String) {
        let key = "\(app)|\(step)"
        write { $0.labels[key] = label; Self.trim(&$0.labels, to: Self.labelCap, keeping: key) }
    }

    // shortcut: plans and labels carry no date, so past the cap arbitrary ones go (never the one just saved); add a learned-at date if users hit the cap.
    private static func trim<V>(_ entries: inout [String: V], to cap: Int, keeping key: String) {
        for old in entries.keys.filter({ $0 != key }).prefix(max(0, entries.count - cap)) { entries[old] = nil }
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

struct VisionBoxResponse {
    let found: Bool
    let bbox: [Double]?   // [xMin, yMin, xMax, yMax] on a 0–1000 scale
    let label: String?
    var confidence: Double? = nil
    var container: [Double]? = nil
    var hint: String = ""
}

enum APIError: Error, LocalizedError {
    case serverError
    case serverMessage(String)
    case decodingError
    case clarify(prompt: String, options: [String])

    var errorDescription: String? {
        switch self {
        case .serverError: return "The model returned an error."
        case .serverMessage(let detail): return detail
        case .decodingError: return "Could not read the model's reply."
        case .clarify(let prompt, _): return prompt
        }
    }
}
