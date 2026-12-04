import XCTest
@testable import Zap

/// The planning flow end to end: the real GuideClient and ModelClient, with only the model
/// replaced by a URLProtocol stub installed through ModelClient.session.
@MainActor
final class PlanningE2ETests: XCTestCase {
    private let planJSON = #"{"task":"New folder","app":"Finder","steps":[{"instruction":"Click File","targetLabel":"File"},{"instruction":"Click New Folder","targetLabel":"New Folder"}]}"#
    private var eventsURL: URL!

    func testAPlanReplyBecomesSteps() async throws {
        try use(.anthropic)
        ModelStub.replies = [(200, anthropicReply(planJSON))]

        let plan = try await GuideClient.shared.generatePlan(task: "make a folder", useMemory: false)

        XCTAssertEqual(plan.app, "Finder")
        XCTAssertEqual(plan.steps.map(\.targetLabel), ["File", "New Folder"])
        XCTAssertEqual(ModelStub.requests.count, 1)
        XCTAssertEqual(ModelStub.requests.first?.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(ModelStub.requests.first?.value(forHTTPHeaderField: "x-api-key"), "test-key")
    }

    func testAClarifyReplyAsksTheLearner() async throws {
        try use(.anthropic)
        ModelStub.replies = [(200, anthropicReply(#"{"clarify":{"prompt":"Which folder?","options":["Desktop","Documents"]}}"#))]

        do {
            _ = try await GuideClient.shared.generatePlan(task: "move it", useMemory: false)
            XCTFail("a clarify reply is not a plan")
        } catch APIError.clarify(let prompt, let options) {
            XCTAssertEqual(prompt, "Which folder?")
            XCTAssertEqual(options, ["Desktop", "Documents"])
        }
    }

    func testASpentCallBudgetMakesNoRequest() async throws {
        try use(.anthropic)
        ModelStub.replies = [(200, anthropicReply(planJSON))]
        ModelClient.callBudget = 0

        do {
            _ = try await GuideClient.shared.generatePlan(task: "make a folder", useMemory: false)
            XCTFail("a spent budget must not call the model")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("enough times"), error.localizedDescription)
        }
        XCTAssertEqual(ModelStub.requests.count, 0)
    }

    /// A refused key fails the same on every model, so the next one in the chain is never billed.
    func testABadKeyStopsTheChainAfterOneRequest() async throws {
        try use(.anthropic)
        XCTAssertEqual(ModelJob.plan.models(for: .anthropic, chosen: "").count, 2)
        ModelStub.replies = [(401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
                             (200, anthropicReply(planJSON))]

        do {
            _ = try await GuideClient.shared.generatePlan(task: "make a folder", useMemory: false)
            XCTFail("a bad key must not hand over to the next model")
        } catch {
            XCTAssertTrue(error is APIError, "\(error)")
        }
        XCTAssertEqual(ModelStub.requests.count, 1)
    }

    func testCancellingMidRequestMakesOneRequest() async throws {
        try use(.anthropic)
        ModelStub.replies = []   // the first request never answers

        let call = Task { try await GuideClient.shared.generatePlan(task: "make a folder", useMemory: false) }
        for _ in 0..<500 where ModelStub.requests.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(ModelStub.requests.count, 1, "the first request should be in flight")
        call.cancel()

        do {
            _ = try await call.value
            XCTFail("a cancelled call must not answer")
        } catch {
            XCTAssertTrue(error is CancellationError || (error as? URLError)?.code == .cancelled, "\(error)")
        }
        XCTAssertEqual(ModelStub.requests.count, 1)
    }

    /// A failed request is not billed; the answer that follows is, once.
    func testEachAnsweredCallWritesOneUsageLine() async throws {
        try use(.anthropic)
        ModelStub.replies = [(500, #"{"type":"error","error":{"type":"api_error","message":"overloaded"}}"#),
                             (200, anthropicReply(planJSON))]

        _ = try await GuideClient.shared.generatePlan(task: "make a folder", useMemory: false)

        XCTAssertEqual(ModelStub.requests.count, 2)
        let lines = try String(contentsOf: eventsURL, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 1)
        let event = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any])
        XCTAssertEqual(event["type"] as? String, "usage")
        XCTAssertEqual(event["job"] as? String, "plan")
        XCTAssertEqual(event["model"] as? String, "claude-sonnet-5-5")
        XCTAssertEqual(event["in"] as? Int, 12)
        XCTAssertEqual(event["out"] as? Int, 34)
    }

    func testOllamaPlansGoToApiChatWithAContextSize() async throws {
        try use(.ollama)
        let reply = try JSONSerialization.data(withJSONObject: ["message": ["content": planJSON],
                                                                "prompt_eval_count": 5, "eval_count": 3])
        ModelStub.replies = [(200, String(decoding: reply, as: UTF8.self))]

        let plan = try await GuideClient.shared.generatePlan(task: "make a folder", useMemory: false)

        XCTAssertEqual(plan.steps.count, 2)
        let request = try XCTUnwrap(ModelStub.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "http://localhost:11434/api/chat")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual((body["options"] as? [String: Any])?["num_ctx"] as? Int, ModelRequest.ollamaContext)
    }

    // MARK: - Helpers

    /// Points every global a model call reads at this test, and puts each back when it ends.
    private func use(_ provider: LLMBackend) throws {
        let settings = AppSettings.shared
        let saved = (backend: settings.llmBackend, model: settings.llmModel, ollama: settings.ollamaBaseURL,
                     keys: KeychainHelper.file, events: DebugLogger.eventsURL,
                     session: ModelClient.session, budget: ModelClient.callBudget, usage: ModelClient.lastUsage)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zap-e2e-\(UUID().uuidString)", isDirectory: true)
        KeychainHelper.file = folder.appendingPathComponent("keys.json")   // before anything warms the key cache
        eventsURL = folder.appendingPathComponent("events.jsonl")
        DebugLogger.eventsURL = eventsURL
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ModelStub.self]
        ModelClient.session = URLSession(configuration: config)
        ModelClient.callBudget = nil
        ModelStub.reset()
        // Backend first: the model is saved as the current backend's choice. "" runs the job's own chain.
        settings.llmBackend = provider
        settings.llmModel = ""
        settings.ollamaBaseURL = "http://localhost:11434"
        let oldKey = settings.apiKey(for: provider)
        if provider.needsAPIKey { try settings.setAPIKey("test-key") }

        addTeardownBlock { @MainActor in
            // The key goes back while the backend and key file are still this test's.
            if provider.needsAPIKey { try? settings.setAPIKey(oldKey) }
            settings.llmBackend = saved.backend
            settings.llmModel = saved.model
            settings.ollamaBaseURL = saved.ollama
            KeychainHelper.file = saved.keys
            DebugLogger.eventsURL = saved.events
            ModelClient.session = saved.session
            ModelClient.callBudget = saved.budget
            ModelClient.lastUsage = saved.usage
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func anthropicReply(_ text: String) -> String {
        let reply: [String: Any] = ["content": [["type": "text", "text": text]],
                                    "usage": ["input_tokens": 12, "output_tokens": 34]]
        return String(decoding: try! JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
    }
}

/// Plays the model: records each request (with its body) and answers with the next of `replies`;
/// when none are left the request never answers, so it stays in flight until cancelled.
private final class ModelStub: URLProtocol {
    private static let lock = NSLock()
    private static var _requests: [URLRequest] = []
    private static var _replies: [(Int, String)] = []
    static var requests: [URLRequest] { lock.withLock { _requests } }
    static var replies: [(Int, String)] {
        get { lock.withLock { _replies } }
        set { lock.withLock { _replies = newValue } }
    }
    static func reset() { lock.withLock { _requests = []; _replies = [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var request = self.request
        // URLSession hands a protocol the body as a stream.
        if request.httpBody == nil, let stream = request.httpBodyStream {
            var body = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            stream.open()
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                body.append(buffer, count: n)
            }
            stream.close()
            request.httpBody = body
        }
        let reply: (Int, String)? = Self.lock.withLock {
            Self._requests.append(request)
            return Self._replies.isEmpty ? nil : Self._replies.removeFirst()
        }
        guard let (status, body) = reply else { return }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
