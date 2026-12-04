import XCTest
@testable import Zap

/// A vague request ("send a photo to Sai") gets one question instead of a guess, and the
/// user's answer finishes that request instead of starting a new one.
@MainActor
final class ClarifyTests: XCTestCase {
    override func tearDown() { GuideModule.pendingQuestion = nil }

    func testTheAnswerJoinsTheRequestItAnswersOnce() {
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app should we use?", ["WhatsApp", "Messages"], Date())
        XCTAssertEqual(GuideModule.answeringPending("WhatsApp"),
                       "send a photo to Sai (Zap asked: Which app should we use? The user answered: WhatsApp)")
        XCTAssertNil(GuideModule.answeringPending("open Notes"), "the question is used up; the next line is a new request")
    }

    func testAnOldQuestionDoesNotSwallowANewRequest() {
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app?", [], Date(timeIntervalSinceNow: -600))
        XCTAssertNil(GuideModule.answeringPending("empty the bin"))
        XCTAssertNil(GuideModule.pendingQuestion)
    }

    func testAShortReplyOrOneNamingAnOptionIsTheAnswer() {
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app?", ["WhatsApp", "Messages"], Date())
        XCTAssertNotNil(GuideModule.answeringPending("use whatsapp please"))
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app?", ["WhatsApp", "Messages"], Date())
        XCTAssertNotNil(GuideModule.answeringPending("I think I would rather send it with whatsapp today"),
                        "a long reply that names an offered option still answers")
    }

    func testALongUnrelatedLineIsANewRequest() {
        GuideModule.pendingQuestion = ("send a photo to Sai", "Which app?", ["WhatsApp", "Messages"], Date())
        XCTAssertNil(GuideModule.answeringPending("what does this error mean on my screen"))
        XCTAssertNil(GuideModule.pendingQuestion, "the question is dropped so it cannot catch a later line")
    }

    func testThePlannerAsksInsteadOfGuessingAndNeverWritesForTheUser() {
        let prompt = GuidePrompts.desktopSystem
        XCTAssertTrue(prompt.contains(#"{"clarify": {"prompt""#), "the planner must know it can ask")
        XCTAssertTrue(prompt.contains("NEVER invent words for the user"))
        XCTAssertTrue(prompt.contains("The user answered"))
    }
}
