import XCTest
@testable import Zap

final class Fix25QuotaMessageTests: XCTestCase {
    func testOpenAIOutOfCreditPointsAtBillingNotRetry() {
        let body = Data(#"{"error":{"message":"You exceeded your current quota, please check your plan and billing details. For more information on this error, read the docs.","type":"insufficient_quota","param":null,"code":"insufficient_quota"}}"#.utf8)
        let message = LLMErrorParsing.friendlyMessage(from: body, status: 429, provider: .openAI)
        XCTAssertTrue(message.contains("billing"), message)
        XCTAssertFalse(message.contains("Try again"), message)
        XCTAssertTrue(message.contains("OpenAI account is out of credit"), message)

        let bare = LLMErrorParsing.actionableHint(for: 429, message: "insufficient_quota", provider: .openAI)
        XCTAssertEqual(bare?.contains("billing"), true)
    }

    func testPlainRateLimitStillSaysTryAgain() {
        let body = Data(#"{"error":{"message":"Rate limit reached for gpt-4o in organization org-x on tokens per min (TPM): Limit 30000, Used 30000. Please try again in 1s.","type":"tokens","code":"rate_limit_exceeded"}}"#.utf8)
        XCTAssertEqual(LLMErrorParsing.friendlyMessage(from: body, status: 429, provider: .openAI),
                       "OpenAI rate-limited this request. Try again in a moment.")
    }

    func testGeminiFreeTierMessageUnchanged() {
        let message = "You exceeded your current quota, please check your plan and billing details. Quota exceeded for metric: generativelanguage.googleapis.com/generate_content_free_tier_requests, limit: 0"
        XCTAssertEqual(LLMErrorParsing.actionableHint(for: 429, message: message, provider: .gemini),
                       "Your Google Gemini key is out of free-tier quota for this model. Either switch to a model that still has free quota (try gemini-3.8-flash) in Settings → AI Provider, or enable billing for this Google Cloud project at aistudio.google.com.")
    }
}
