import XCTest
@testable import Zap

final class NetworkProdTests: XCTestCase {
    /// Gemini's real bad-key reply: a 400 whose body always carries a "details" array.
    private let geminiBadKey = Data(#"""
    {"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT",
    "details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"API_KEY_INVALID","domain":"googleapis.com"}]}}
    """#.utf8)

    func testBadKeyIsRecognised() {
        XCTAssertTrue(ModelRequest.isBadKey(status: 400, body: geminiBadKey))
        XCTAssertTrue(ModelRequest.isBadKey(status: 401, body: Data()))
        XCTAssertTrue(ModelRequest.isBadKey(status: 403, body: Data()))
        XCTAssertTrue(ModelRequest.isBadKey(status: 400, body: Data(#"{"error":{"code":"invalid_api_key"}}"#.utf8)))
        XCTAssertFalse(ModelRequest.isBadKey(status: 400, body: Data(#"{"error":{"message":"Unknown name \"thinkingLevel\""}}"#.utf8)))
        XCTAssertFalse(ModelRequest.isBadKey(status: 200, body: Data(#"{"text":"ok"}"#.utf8)))
    }

    func testBadKeyIsNotTakenForAnUnknownOptionalField() {
        XCTAssertFalse(ModelRequest.rejectsOptionalField(status: 400, body: geminiBadKey))
    }

    /// A 2xx is billed even when Zap can't read the reply, so it must still be counted.
    @MainActor
    func testAnUnreadableBilledReplyStillLogsUsageWithRunAndOnDevice() async throws {
        let settings = AppSettings.shared
        let (backend, base, events, run) = (settings.llmBackend, settings.ollamaBaseURL, DebugLogger.eventsURL, DebugLogger.runID)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zap-usage-\(UUID().uuidString).jsonl")
        settings.llmBackend = .ollama
        settings.ollamaBaseURL = "http://localhost:11434"
        DebugLogger.eventsURL = file
        DebugLogger.runID = "run-d2"
        defer {
            settings.llmBackend = backend; settings.ollamaBaseURL = base
            DebugLogger.eventsURL = events; DebugLogger.runID = run
            try? FileManager.default.removeItem(at: file)
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UnreadableReplyStub.self]

        do {
            _ = try await ModelClient.generate(ModelRequest(prompt: "p"), job: .pick, session: URLSession(configuration: config))
            XCTFail("an unreadable reply is not an answer")
        } catch {}

        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 1)
        let event = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any])
        XCTAssertEqual(event["type"] as? String, "usage")
        XCTAssertEqual(event["run"] as? String, "run-d2")
        XCTAssertEqual(event["onDevice"] as? Bool, true)
    }

    /// Stopping a guide must not hand over to the next model: each call there costs the user money.
    @MainActor
    func testCancellingStopsAfterTheRequestInFlight() async throws {
        let settings = AppSettings.shared
        let (backend, base) = (settings.llmBackend, settings.ollamaBaseURL)
        settings.llmBackend = .ollama   // no key needed, so the test never reads the Keychain
        settings.ollamaBaseURL = "http://localhost:11434"
        defer { settings.llmBackend = backend; settings.ollamaBaseURL = base }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingStub.self]
        HangingStub.started = 0

        let call = Task { try await ModelClient.generate(ModelRequest(prompt: "p"), job: .plan, session: URLSession(configuration: config)) }
        for _ in 0..<500 where HangingStub.started == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(HangingStub.started, 1, "the first request should be in flight")
        call.cancel()

        do {
            _ = try await call.value
            XCTFail("a cancelled call must not answer")
        } catch {
            XCTAssertTrue(error is CancellationError || (error as? URLError)?.code == .cancelled, "\(error)")
        }
        XCTAssertEqual(HangingStub.started, 1)
    }

    /// Offline or slow cloud calls read as a next step, not raw system text.
    func testCloudNetworkErrorsReadAsANextStep() {
        let offline = "You're offline. Zap needs the internet for Google Gemini, or pick a local model in Settings → AI Provider."
        for code: URLError.Code in [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed] {
            XCTAssertEqual(LLMErrorParsing.networkMessage(for: URLError(code), provider: .gemini), offline, "\(code)")
        }
        XCTAssertEqual(LLMErrorParsing.networkMessage(for: URLError(.timedOut), provider: .anthropic),
                       "Anthropic took too long to answer. Try again, or pick a faster model in Settings.")
        XCTAssertNil(LLMErrorParsing.networkMessage(for: URLError(.badServerResponse), provider: .openAI))
    }

    /// Ollama's /api/show is asked once per address and model, not before every screenshot; a failed lookup is asked again.
    @MainActor
    func testOllamaVisionCheckIsAskedOnceAnswered() async throws {
        let settings = AppSettings.shared
        let (backend, base) = (settings.llmBackend, settings.ollamaBaseURL)
        settings.llmBackend = .ollama
        settings.ollamaBaseURL = "http://localhost:11434/\(UUID().uuidString)"   // fresh: the cache outlives one test
        defer { settings.llmBackend = backend; settings.ollamaBaseURL = base }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VisionStub.self]
        let session = URLSession(configuration: config)
        let request = ModelRequest(prompt: "p", images: [.init(base64: "AAAA", mimeType: "image/png")])

        VisionStub.showStatus = 500
        for _ in 0..<2 { _ = try await ModelClient.generate(request, job: .pick, session: session) }
        XCTAssertEqual(VisionStub.shows, 2, "a failed lookup is asked again")
        VisionStub.showStatus = 200
        for _ in 0..<3 { _ = try await ModelClient.generate(request, job: .pick, session: session) }
        XCTAssertEqual(VisionStub.shows, 3, "an answer holds for the session")
    }
}

/// Ollama: /api/show answers `showStatus` with vision, /api/chat answers "ok".
private final class VisionStub: URLProtocol {
    private static let lock = NSLock()
    private static var _shows = 0, _showStatus = 200
    static var shows: Int { lock.withLock { _shows } }
    static var showStatus: Int {
        get { lock.withLock { _showStatus } }
        set { lock.withLock { _showStatus = newValue } }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let isShow = request.url?.path.hasSuffix("/api/show") == true
        if isShow { Self.lock.withLock { Self._shows += 1 } }
        let status = isShow ? Self.showStatus : 200
        let body = isShow ? #"{"capabilities":["completion","vision"]}"# : #"{"message":{"content":"ok"}}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Never answers, so a request stays in flight until it is cancelled.
private final class HangingStub: URLProtocol {
    private static let lock = NSLock()
    private static var _started = 0
    static var started: Int {
        get { lock.withLock { _started } }
        set { lock.withLock { _started = newValue } }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.started += 1 }
    override func stopLoading() {}
}

/// Answers every request with a 200 whose body is not a model reply.
private final class UnreadableReplyStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("not json".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
