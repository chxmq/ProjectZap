import XCTest
@testable import Zap

final class ModelClientTests: XCTestCase {
    private let screenshot = ModelRequest.Image(base64: "AAAA", mimeType: "image/jpeg")
    private let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "reply": ["type": "string", "maxLength": 400],
            "confidence": ["type": "number", "minimum": 0, "maximum": 1],
            "spots": ["type": "array", "items": ["type": "object", "properties": ["id": ["type": "integer"]]]],
        ],
        "required": ["reply"],
    ]

    // MARK: Model chains

    func testEachProviderLeadsWithItsCurrentBestModel() {
        XCTAssertEqual(ModelJob.answer.models(for: .gemini, chosen: "gemini-4-hydrogen"), ["gemini-4-hydrogen", "gemini-3.5-flash-lite"])
        XCTAssertEqual(ModelJob.pick.models(for: .gemini, chosen: "gemini-4-hydrogen"), ["gemini-3.5-flash-lite"])
        XCTAssertEqual(ModelJob.plan.models(for: .anthropic, chosen: "claude-opus-5-5"), ["claude-opus-5-5", "claude-sonnet-5-5"])
        XCTAssertEqual(ModelJob.pick.models(for: .anthropic, chosen: "claude-opus-5-5"), ["claude-haiku-5-5"])
        XCTAssertEqual(ModelJob.ground.models(for: .openAI, chosen: "gpt-6.1-terra"), ["gpt-6.1-terra", "gpt-6-luna"])
        XCTAssertEqual(ModelJob.answer.models(for: .groq, chosen: "qwen/qwen3.8-27b"), ["qwen/qwen3.8-27b"])
        XCTAssertEqual(ModelJob.answer.models(for: .ollama, chosen: "qwen3.5:9b"), ["qwen3.5:9b"])
        for provider in LLMBackend.allCases {
            XCTAssertEqual(provider.defaultModel, ModelJob.answer.models(for: provider, chosen: "").first, "\(provider)")
        }
    }

    func testAModelPickedInSettingsGoesFirstForEveryJob() {
        XCTAssertEqual(ModelJob.pick.models(for: .anthropic, chosen: "claude-sonnet-5-5"), ["claude-sonnet-5-5", "claude-haiku-5-5"])
        XCTAssertEqual(ModelJob.answer.models(for: .ollama, chosen: "qwen3.8:27b"), ["qwen3.8:27b"])
        XCTAssertEqual(ModelJob.plan.models(for: .openAI, chosen: " gpt-6-luna "), ["gpt-6-luna", "gpt-6.1-terra"])
    }

    func testRetiredDefaultsAreReplaced() {
        for old in ["gpt-4o", "claude-3-5-sonnet-20241022", "llama-3.2-90b-vision-preview", "qwen3-vl:8b", "gemini-2.5-flash"] {
            XCTAssertTrue(LLMBackend.isRetired(old), old)
        }
        for provider in LLMBackend.allCases {
            XCTAssertFalse(LLMBackend.isRetired(provider.defaultModel), "\(provider)")
            provider.suggestedModels.forEach { XCTAssertFalse(LLMBackend.isRetired($0), $0) }
        }
    }

    // MARK: Gemini

    func testGeminiGroundingSendsUltraHighImagesAndALowThinkingLevel() throws {
        let body = ModelRequest(system: "sys", prompt: "find Save", images: [screenshot]).geminiBody(for: .ground)
        let parts = try XCTUnwrap(((body["contents"] as? [[String: Any]])?.first)?["parts"] as? [[String: Any]])
        XCTAssertEqual((parts[1]["mediaResolution"] as? [String: String])?["level"], "MEDIA_RESOLUTION_ULTRA_HIGH")
        let config = try XCTUnwrap(body["generationConfig"] as? [String: Any])
        XCTAssertEqual((config["thinkingConfig"] as? [String: String])?["thinkingLevel"], "LOW")
        XCTAssertNil(config["temperature"], "Gemini 4 rejects out-of-range sampling values; Zap sends none")
        XCTAssertNil((config["thinkingConfig"] as? [String: Any])?["thinkingBudget"], "thinkingBudget plus thinkingLevel is a 400")
        XCTAssertEqual(((body["systemInstruction"] as? [String: Any])?["parts"] as? [[String: String]])?.first?["text"], "sys")
    }

    func testGeminiSchemaIsSentAsResponseJsonSchema() throws {
        let config = try XCTUnwrap(ModelRequest(prompt: "p", schema: schema).geminiBody(for: .answer)["generationConfig"] as? [String: Any])
        XCTAssertEqual(config["responseMimeType"] as? String, "application/json")
        XCTAssertNotNil(config["responseJsonSchema"])
        XCTAssertNil(config["responseSchema"], "responseSchema is gone from the current API reference")
    }

    func testOlderModelsGetTheRequestWithoutTheNewestFields() throws {
        let body = ModelRequest(prompt: "p", images: [screenshot]).geminiBody(for: .answer, includeOptional: false)
        let parts = try XCTUnwrap(((body["contents"] as? [[String: Any]])?.first)?["parts"] as? [[String: Any]])
        XCTAssertNil(parts[1]["mediaResolution"])
        XCTAssertNil((body["generationConfig"] as? [String: Any])?["thinkingConfig"])
        let refusal = Data(#"{"error":{"message":"Unknown name \"thinkingLevel\" at 'generation_config'"}}"#.utf8)
        XCTAssertTrue(ModelRequest.rejectsOptionalField(status: 400, body: refusal))
        XCTAssertFalse(ModelRequest.rejectsOptionalField(status: 429, body: refusal))
        XCTAssertFalse(ModelRequest.rejectsOptionalField(status: 400, body: Data(#"{"error":{"message":"API key not valid"}}"#.utf8)))
    }

    // MARK: Claude

    func testClaudeGetsImageFirstAStrictSchemaAndLowEffort() throws {
        let body = ModelRequest(system: "sys", prompt: "what is this?", images: [screenshot], schema: schema)
            .anthropicBody(model: "claude-opus-5-5", job: .answer)
        XCTAssertEqual(body["system"] as? String, "sys")
        XCTAssertEqual(body["max_tokens"] as? Int, ModelRequest.anthropicMaxTokens)
        XCTAssertNil(body["temperature"])
        XCTAssertNil(body["thinking"], "thinking stays adaptive; disabling it is a 400 on Opus 5.5")
        let content = try XCTUnwrap(((body["messages"] as? [[String: Any]])?.first)?["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["image", "text"])
        XCTAssertEqual((content[0]["source"] as? [String: Any])?["media_type"] as? String, "image/jpeg")
        let output = try XCTUnwrap(body["output_config"] as? [String: Any])
        XCTAssertEqual(output["effort"] as? String, "low")
        let sent = try XCTUnwrap((output["format"] as? [String: Any])?["schema"] as? [String: Any])
        XCTAssertEqual(sent["additionalProperties"] as? Bool, false)
        let props = try XCTUnwrap(sent["properties"] as? [String: [String: Any]])
        XCTAssertNil(props["reply"]?["maxLength"])
        XCTAssertNil(props["confidence"]?["minimum"])
        XCTAssertEqual((props["spots"]?["items"] as? [String: Any])?["additionalProperties"] as? Bool, false)
        XCTAssertEqual(body["fallbacks"] as? String, "default")
    }

    func testHaikuTakesNoRefusalFallbackAndOlderRetryDropsTheNewFields() {
        XCTAssertNil(ModelRequest(prompt: "p").anthropicBody(model: "claude-haiku-5-5", job: .pick)["fallbacks"])
        let bare = ModelRequest(prompt: "p", schema: schema).anthropicBody(model: "claude-opus-5-5", job: .answer, includeOptional: false)
        XCTAssertNil(bare["output_config"])
        XCTAssertNil(bare["fallbacks"])
    }

    func testClaudeReplySkipsThinkingAndARefusalIsNoReply() {
        let reply = Data(#"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":" {\"ok\":true} "}],"stop_reason":"end_turn"}"#.utf8)
        XCTAssertEqual(ModelRequest.replyText(from: reply, provider: .anthropic), #"{"ok":true}"#)
        let refusal = Data(#"{"content":[{"type":"text","text":"I can't help with that."}],"stop_reason":"refusal"}"#.utf8)
        XCTAssertNil(ModelRequest.replyText(from: refusal, provider: .anthropic))
        XCTAssertTrue(ModelRequest.refused(refusal))
    }

    // MARK: OpenAI-compatible

    func testChatBodyCarriesSystemImageAndSchema() throws {
        let body = ModelRequest(system: "sys", prompt: "p", images: [screenshot], schema: schema)
            .chatBody(model: "gpt-6.1-terra", job: .answer, provider: .openAI)
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["role"] as? String, "system")
        let parts = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual((parts[1]["image_url"] as? [String: Any])?["url"] as? String, "data:image/jpeg;base64,AAAA")
        XCTAssertEqual((body["response_format"] as? [String: Any])?["type"] as? String, "json_schema")
        XCTAssertEqual(body["reasoning_effort"] as? String, "low")
    }

    func testEachChatProviderGetsOnlyTheReasoningSettingItUnderstands() {
        let request = ModelRequest(prompt: "p", json: true)
        XCTAssertNil(request.chatBody(model: "qwen/qwen3.8-27b", job: .plan, provider: .groq)["reasoning_effort"])
        XCTAssertNil(request.chatBody(model: "m", job: .plan, provider: .customLocal)["reasoning_effort"])
        XCTAssertEqual((request.chatBody(model: "m", job: .plan, provider: .groq)["response_format"] as? [String: String])?["type"], "json_object")
        let bare = request.chatBody(model: "m", job: .plan, provider: .openAI, includeOptional: false)
        XCTAssertNil(bare["response_format"])
        XCTAssertNil(bare["reasoning_effort"])
    }

    // MARK: Usage, caps and privacy

    func testUsageIsReadFromEveryReplyShapeWithThinkingCountedAsOutput() throws {
        let gemini = #"{"usageMetadata": {"promptTokenCount": 1200, "candidatesTokenCount": 80, "thoughtsTokenCount": 300}}"#
        let claude = #"{"usage": {"input_tokens": 9000, "output_tokens": 450}}"#
        let chat = #"{"usage": {"prompt_tokens": 3100, "completion_tokens": 64}}"#
        XCTAssertTrue(try XCTUnwrap(ModelRequest.usage(from: Data(gemini.utf8), provider: .gemini)) == (1200, 380))
        XCTAssertTrue(try XCTUnwrap(ModelRequest.usage(from: Data(claude.utf8), provider: .anthropic)) == (9000, 450))
        XCTAssertTrue(try XCTUnwrap(ModelRequest.usage(from: Data(chat.utf8), provider: .customLocal)) == (3100, 64))
        let ollama = #"{"message": {"content": "ok"}, "prompt_eval_count": 9820, "eval_count": 41}"#
        XCTAssertTrue(try XCTUnwrap(ModelRequest.usage(from: Data(ollama.utf8), provider: .ollama)) == (9820, 41))
        XCTAssertNil(ModelRequest.usage(from: Data("{}".utf8), provider: .anthropic))
    }

    func testLocalServersGetTheOutputCapTheyHonour() {
        let request = ModelRequest(prompt: "p")
        let local = request.chatBody(model: "m", job: .ground, provider: .customLocal)
        XCTAssertEqual(local["max_tokens"] as? Int, ModelJob.ground.maxOutputTokens)
        XCTAssertNil(local["max_completion_tokens"])
        XCTAssertEqual(request.chatBody(model: "m", job: .ground, provider: .openAI)["max_completion_tokens"] as? Int,
                       ModelJob.ground.maxOutputTokens)
    }

    func testOllamaGetsItsOwnAPIWithAWindowBigEnoughForThePlanner() throws {
        let request = ModelRequest(system: "sys", prompt: "p", images: [screenshot], json: true)
        let body = request.ollamaBody(model: "qwen3-vl:8b", job: .plan)
        let options = try XCTUnwrap(body["options"] as? [String: Int])
        XCTAssertEqual(options["num_ctx"], ModelRequest.ollamaContext)
        XCTAssertGreaterThan(ModelRequest.ollamaContext, 12_000, "the planner prompt is ~9K tokens")
        XCTAssertEqual(options["num_predict"], ModelJob.plan.maxOutputTokens)
        XCTAssertEqual(body["stream"] as? Bool, false)
        XCTAssertEqual(body["format"] as? String, "json")
        XCTAssertEqual(body["think"] as? Bool, false)
        XCTAssertNil(request.ollamaBody(model: "m", job: .plan, includeOptional: false)["think"])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["role"] as? String, "system")
        XCTAssertEqual(messages.last?["images"] as? [String], ["AAAA"])
        let reply = Data(#"{"message": {"role": "assistant", "content": "<think>hm</think>{\"ok\":1}"}, "done": true}"#.utf8)
        XCTAssertEqual(ModelRequest.replyText(from: reply, provider: .ollama), #"{"ok":1}"#)
    }

    func testPasswordManagersNeverGoToACloudModel() {
        XCTAssertTrue(GuideConfig.blocksCloud(bundleID: "com.1password.1password", onDevice: false))
        XCTAssertTrue(GuideConfig.blocksCloud(bundleID: "com.apple.Passwords", onDevice: false))
        XCTAssertTrue(GuideConfig.blocksCloud(bundleID: "com.bitwarden.desktop", onDevice: false))
        XCTAssertFalse(GuideConfig.blocksCloud(bundleID: "com.apple.Passwords", onDevice: true), "a local model still helps")
        XCTAssertFalse(GuideConfig.blocksCloud(bundleID: "com.apple.finder", onDevice: false))
        XCTAssertFalse(GuideConfig.blocksCloud(bundleID: "", onDevice: false))
    }

    @MainActor
    func testASpentTaskBudgetStopsModelCallsBeforeTheNetwork() async {
        let settings = AppSettings.shared
        let backend = settings.llmBackend
        settings.llmBackend = .ollama   // no key needed, so the budget is what stops it
        ModelClient.callBudget = 0
        defer { ModelClient.callBudget = nil; settings.llmBackend = backend }
        do {
            _ = try await ModelClient.generate(ModelRequest(prompt: "p"), job: .pick)
            XCTFail("a spent budget must not call the model")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("enough times"), error.localizedDescription)
        }
    }

    func testChatReplyDropsInlineThinking() {
        let reply = Data(#"{"choices":[{"message":{"role":"assistant","content":"<think>hmm\nlet me see</think>\n{\"ok\":1}"}}]}"#.utf8)
        XCTAssertEqual(ModelRequest.replyText(from: reply, provider: .customLocal), #"{"ok":1}"#)
        XCTAssertNil(ModelRequest.replyText(from: Data(#"{"choices":[]}"#.utf8), provider: .openAI))
    }

    func testGeminiReplySkipsThoughtSummaries() {
        let reply = Data(#"{"candidates":[{"content":{"parts":[{"text":"thinking…","thought":true},{"text":" {\"ok\":true} "}]}}]}"#.utf8)
        XCTAssertEqual(ModelRequest.replyText(from: reply, provider: .gemini), #"{"ok":true}"#)
        XCTAssertNil(ModelRequest.replyText(from: Data(#"{"candidates":[]}"#.utf8), provider: .gemini))
    }

    // MARK: Routing and grounding

    func testErrorsNameTheProviderThatRefused() {
        let refused = LLMErrorParsing.actionableHint(for: 401, message: "invalid x-api-key", provider: .anthropic)
        XCTAssertEqual(refused?.contains("Anthropic rejected your API key"), true)
        XCTAssertEqual(refused?.contains("Gemini"), false)
        XCTAssertEqual(LLMErrorParsing.actionableHint(for: 429, message: "rate limit", provider: .groq)?.hasPrefix("Groq"), true)
        XCTAssertEqual(LLMErrorParsing.actionableHint(for: 429, message: "free_tier_requests, limit: 0", provider: .gemini)?
            .contains("free-tier quota"), true)
    }

    func testKeyPrefixesCatchACutOffPaste() {
        XCTAssertFalse("k-ant-usr-abc".hasPrefix(LLMBackend.anthropic.keyPrefix!))
        XCTAssertTrue("sk-ant-api03-abc".hasPrefix(LLMBackend.anthropic.keyPrefix!))
        XCTAssertNil(LLMBackend.ollama.keyPrefix)
    }

    func testEndpointsForEveryProvider() {
        func route(_ p: LLMBackend) -> ModelRoute {
            ModelRoute(provider: p, chosenModel: "", apiKey: "k", ollamaBaseURL: "http://localhost:11434/", customBaseURL: "http://localhost:8080/v1")
        }
        XCTAssertEqual(route(.gemini).endpoint(model: "gemini-4-hydrogen")?.absoluteString,
                       "https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen:generateContent")
        XCTAssertEqual(route(.anthropic).endpoint(model: "x")?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(route(.openAI).endpoint(model: "x")?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(route(.groq).endpoint(model: "x")?.absoluteString, "https://api.groq.com/openai/v1/chat/completions")
        XCTAssertEqual(route(.ollama).endpoint(model: "x")?.absoluteString, "http://localhost:11434/api/chat")
        XCTAssertEqual(route(.customLocal).endpoint(model: "x")?.absoluteString, "http://localhost:8080/v1/chat/completions")
        XCTAssertFalse(LLMBackend.ollama.needsAPIKey)
        XCTAssertTrue(LLMBackend.anthropic.needsAPIKey)
    }

    func testClaudePixelBoxesLandOnTheSameGridAsEveryoneElse() throws {
        let reply = #"{"Save": [{"bbox": [1024, 300, 1124, 340], "confidence": 0.9}], "container": [900, 280, 1300, 360], "hint": "top right"}"#
        let fromPixels = GuideClient.parseDetection(reply, targetLabel: "Save", pixelSize: CGSize(width: 2048, height: 1000))
        XCTAssertTrue(fromPixels.found)
        let box = try XCTUnwrap(fromPixels.bbox)
        XCTAssertEqual(box[0], 500, accuracy: 0.01)
        XCTAssertEqual(box[1], 300, accuracy: 0.01)
        XCTAssertEqual(box[2], 1124.0 / 2048 * 1000, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(fromPixels.container)[3], 360, accuracy: 0.01)
        // Without a pixel size the same numbers are read as the 0–1000 grid, where 1024 is off the image.
        XCTAssertFalse(GuideClient.parseDetection(reply, targetLabel: "Save").found)
        XCTAssertTrue(GuidePrompts.detection(targetLabel: "Save", stepInstruction: "s", ocrContext: "",
                                             pixelSize: CGSize(width: 2048, height: 1000)).contains("pixels of this 2048x1000 image"))
    }
}
