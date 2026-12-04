import XCTest
@testable import Zap

/// A vague request ("send a photo to Sai") gets one question instead of a guess, and the
/// user's answer finishes that request instead of starting a new one.
@MainActor
final class ClarifyTests: XCTestCase {
    override func tearDown() { GuideModule.pendingQuestion = nil }

    func testTheAnswerJoinsTheRequestItAnswersOnce() {
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app should we use?", Date())
        XCTAssertEqual(GuideModule.answeringPending("WhatsApp"),
                       "send a photo to Sai (Zap asked: Which app should we use? The user answered: WhatsApp)")
        XCTAssertNil(GuideModule.answeringPending("open Notes"), "the question is used up; the next line is a new request")
    }

    func testAnOldQuestionDoesNotSwallowANewRequest() {
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app?", Date(timeIntervalSinceNow: -600))
        XCTAssertNil(GuideModule.answeringPending("empty the bin"))
        XCTAssertNil(GuideModule.pendingQuestion)
    }

    func testThePlannerAsksInsteadOfGuessingAndNeverWritesForTheUser() {
        let prompt = GuidePrompts.desktopSystem
        XCTAssertTrue(prompt.contains(#"{"clarify": {"prompt""#), "the planner must know it can ask")
        XCTAssertTrue(prompt.contains("NEVER invent words for the user"))
        XCTAssertTrue(prompt.contains("The user answered"))
    }
}
