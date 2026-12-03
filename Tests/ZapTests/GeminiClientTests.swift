import XCTest
@testable import Zap

final class GeminiClientTests: XCTestCase {
    private let screenshot = GeminiRequest.Image(base64: "AAAA", mimeType: "image/jpeg")

    func testEachJobLeadsWithTheCurrentModelAndHasAFallback() {
        for job in [GeminiJob.answer, .plan, .ground, .recover] {
            XCTAssertEqual(job.models.first, "gemini-4-hydrogen", "\(job)")
            XCTAssertGreaterThan(job.models.count, 1, "\(job)")
        }
        XCTAssertEqual(GeminiJob.pick.models, ["gemini-3.5-flash-lite"])
    }

    func testGroundingSendsUltraHighImagesAndALowThinkingLevel() throws {
        let body = GeminiRequest(system: "sys", prompt: "find Save", images: [screenshot]).body(for: .ground)
        let parts = try XCTUnwrap(((body["contents"] as? [[String: Any]])?.first)?["parts"] as? [[String: Any]])
        XCTAssertEqual((parts[1]["mediaResolution"] as? [String: String])?["level"], "MEDIA_RESOLUTION_ULTRA_HIGH")
        let config = try XCTUnwrap(body["generationConfig"] as? [String: Any])
        XCTAssertEqual((config["thinkingConfig"] as? [String: String])?["thinkingLevel"], "LOW")
        XCTAssertNil(config["temperature"], "Gemini 4 rejects out-of-range sampling values; Zap sends none")
        XCTAssertNil((config["thinkingConfig"] as? [String: Any])?["thinkingBudget"], "thinkingBudget plus thinkingLevel is a 400")
        XCTAssertEqual(((body["systemInstruction"] as? [String: Any])?["parts"] as? [[String: String]])?.first?["text"], "sys")
    }

    func testSchemaIsSentAsResponseJsonSchema() throws {
        let schema: [String: Any] = ["type": "object", "properties": ["reply": ["type": "string"]]]
        let config = try XCTUnwrap(GeminiRequest(prompt: "p", schema: schema).body(for: .answer)["generationConfig"] as? [String: Any])
        XCTAssertEqual(config["responseMimeType"] as? String, "application/json")
        XCTAssertNotNil(config["responseJsonSchema"])
        XCTAssertNil(config["responseSchema"], "responseSchema is gone from the current API reference")
    }

    func testOlderModelsGetTheRequestWithoutTheNewestFields() throws {
        let body = GeminiRequest(prompt: "p", images: [screenshot]).body(for: .answer, includeOptional: false)
        let parts = try XCTUnwrap(((body["contents"] as? [[String: Any]])?.first)?["parts"] as? [[String: Any]])
        XCTAssertNil(parts[1]["mediaResolution"])
        XCTAssertNil((body["generationConfig"] as? [String: Any])?["thinkingConfig"])
        let refusal = Data(#"{"error":{"message":"Unknown name \"thinkingLevel\" at 'generation_config'"}}"#.utf8)
        XCTAssertTrue(GeminiRequest.rejectsOptionalField(status: 400, body: refusal))
        XCTAssertFalse(GeminiRequest.rejectsOptionalField(status: 429, body: refusal))
        XCTAssertFalse(GeminiRequest.rejectsOptionalField(status: 400, body: Data(#"{"error":{"message":"API key not valid"}}"#.utf8)))
    }

    func testReplyTextSkipsThoughtSummaries() {
        let reply = Data(#"{"candidates":[{"content":{"parts":[{"text":"thinking…","thought":true},{"text":" {\"ok\":true} "}]}}]}"#.utf8)
        XCTAssertEqual(GeminiRequest.replyText(from: reply), #"{"ok":true}"#)
        XCTAssertNil(GeminiRequest.replyText(from: Data(#"{"candidates":[]}"#.utf8)))
    }
}
