import XCTest
@testable import Zap

final class PlanProdTests: XCTestCase {
    private func autoAdvance(_ value: Any) -> Double? {
        PlanParser.stepFromDict(["instruction": "Wait", "action": "info", "autoAdvanceSeconds": value],
                                fallbackIndex: 1)?.autoAdvanceSeconds
    }

    // A model-supplied delay must stay in 0...600 so the engine's nanosecond conversion can't trap.
    func testAutoAdvanceSecondsIsClamped() {
        XCTAssertEqual(autoAdvance(1e30), 600)
        XCTAssertEqual(autoAdvance(-5.0), 0)
        XCTAssertEqual(autoAdvance(Double.nan), 0)
        XCTAssertEqual(autoAdvance(4), 4)
    }

    func testHugeAutoAdvanceFromJSONIsClamped() throws {
        let json = #"{"steps":[{"instruction":"Wait","action":"info","autoAdvanceSeconds":1e30}]}"#
        let plan = try PlanParser.parsePlan(from: Data(json.utf8), fallbackTask: "t")
        XCTAssertEqual(plan.steps.first?.autoAdvanceSeconds, 600)
    }

    // Onboarding's AI provider row: a local provider needs no key, a cloud one needs a saved key.
    func testOnboardingProviderReadiness() {
        XCTAssertTrue(OnboardingView.providerReady(.ollama, apiKey: nil))
        XCTAssertTrue(OnboardingView.providerReady(.customLocal, apiKey: nil))
        XCTAssertFalse(OnboardingView.providerReady(.anthropic, apiKey: nil))
        XCTAssertFalse(OnboardingView.providerReady(.openAI, apiKey: ""))
        XCTAssertTrue(OnboardingView.providerReady(.gemini, apiKey: "AIzaKey"))
    }
}
