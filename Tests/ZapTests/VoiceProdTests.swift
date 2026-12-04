import XCTest
@testable import Zap

final class VoiceProdTests: XCTestCase {

    // F1: a Hindi/Punjabi voice must get Hindi/Punjabi words, so the prompts ask for them.
    func testPromptsAskForChosenLanguage() {
        let plan = { (l: LanguagePreference) in
            GuidePrompts.planUser(task: "Empty the bin", screenContext: "", sessionContext: "", userContext: "", language: l)
        }
        let recovery = { (l: LanguagePreference) in
            GuidePrompts.recoveryUser(task: "t", stepIndex: 1, totalSteps: 2, instruction: "Click Bin",
                                      targetLabel: "Bin", userMessage: "", language: l)
        }
        for build in [plan, recovery] {
            XCTAssertTrue(build(.hindi).contains("Write every instruction and any question in Hindi."))
            XCTAssertTrue(build(.punjabi).contains("Write every instruction and any question in Punjabi."))
            XCTAssertFalse(build(.english).contains("Write every instruction"))
        }
        XCTAssertEqual(plan(.english), "Task: Empty the bin", "English must leave the prompt unchanged")
    }

    // F2: every shortcut is a key step, so a destructive shortcut must get the caution too.
    func testDestructiveKeyStepIsRiskyButInfoStepIsNot() {
        func step(_ instruction: String, _ action: StepAction, key: String? = nil) -> Step {
            Step(index: 1, instruction: instruction, findDescription: "", targetLabel: "", elementDescription: "",
                 action: action, key: key, screenRegion: .fullScreen)
        }
        XCTAssertTrue(step("Press Shift+Command+Delete to empty the Trash", .key, key: "shift+command+delete").isRisky)
        XCTAssertFalse(step("Your files will not be deleted; just wait a moment.", .info).isRisky)
    }

    // F4: the voice tests must leave no defaults suite or language preference behind.
    func testVoiceTestsLeaveNoPreferencesBehind() throws {
        try VoiceTests().testVoiceChoiceIsSavedAndStartsAsAppleWithHeart()
        XCTAssertTrue((UserDefaults.standard.persistentDomain(forName: VoiceTests.suiteName) ?? [:]).isEmpty)

        let key = LanguagePreference.defaultsKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        for start in ["pa-IN", nil] {
            UserDefaults.standard.set(start, forKey: key)
            let fix19 = Fix19LanguageTests()
            fix19.setUp()
            fix19.testPickedLanguageRoundTripsThroughCurrent()
            fix19.tearDown()
            XCTAssertEqual(UserDefaults.standard.string(forKey: key), start)
        }
    }
}
