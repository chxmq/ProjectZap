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
