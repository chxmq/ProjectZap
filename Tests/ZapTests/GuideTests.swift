import XCTest
@testable import Zap

final class GuideTests: XCTestCase {
    func testGuidanceBacksOffAsATaskIsLearned() {
        XCTAssertEqual((0...6).map { LearnerProgress.fade(afterCompletions: $0, enabled: true) },
                       [.full, .full, .short, .short, .tryFirst, .tryFirst, .tryFirst])
        XCTAssertEqual(LearnerProgress.fade(afterCompletions: 9, enabled: false), .full)
    }

    func testCompletionsAreCountedPerTaskIgnoringCaseAndSpacing() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "zap.guide.tests.\(UUID())"))
        LearnerProgress.recordCompletion(of: "Make a  new Folder", defaults: defaults)
        LearnerProgress.recordCompletion(of: "make a new folder", defaults: defaults)
        XCTAssertEqual(LearnerProgress.completions(of: "MAKE A NEW FOLDER", defaults: defaults), 2)
        XCTAssertEqual(LearnerProgress.completions(of: "empty the bin", defaults: defaults), 0)
    }

    func testShortCueKeepsTheFirstClauseAndCutsAtAWord() {
        XCTAssertEqual(LearnerProgress.short("Click File, then choose New Folder."), "Click File")
        let long = LearnerProgress.short("Open the Appearance pane in the System Settings sidebar on the left")
        XCTAssertLessThanOrEqual(long.count, 41)
        XCTAssertTrue(long.hasSuffix("…"))
        XCTAssertFalse(long.dropLast().hasSuffix(" "))
    }

    func testDetectionReplyGivesBoxConfidenceContainerAndHint() {
        let reply = """
        I can see the toolbar.
        ```json
        {"Share": [{"bbox": [100, 200, 140, 240], "confidence": 0.9}], "container": [50, 180, 600, 260], "hint": "right of Save"}
        ```
        """
        let r = GuideClient.parseDetection(reply, targetLabel: "Share")
        XCTAssertTrue(r.found)
        XCTAssertEqual(r.bbox, [100, 200, 140, 240])
        XCTAssertEqual(r.confidence, 0.9)
        XCTAssertEqual(r.container, [50, 180, 600, 260])
        XCTAssertEqual(r.hint, "right of Save")
    }

    func testDetectionRejectsAnEmptyOrInvertedBoxButKeepsTheContainer() {
        let empty = GuideClient.parseDetection(#"{"Gear": [], "container": [0, 0, 500, 80], "hint": "top bar"}"#, targetLabel: "Gear")
        XCTAssertFalse(empty.found)
        XCTAssertEqual(empty.container, [0, 0, 500, 80])
        XCTAssertFalse(GuideClient.parseDetection(#"{"Gear": [{"bbox": [300, 10, 200, 40]}]}"#, targetLabel: "Gear").found)
        XCTAssertFalse(GuideClient.parseDetection("no json here", targetLabel: "Gear").found)
    }

    func testLearnedPlansLabelsAndPicksPersistOnDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let memory = GuideMemory(folder: folder)
        let step = Step(index: 1, instruction: "Click File", findDescription: "File menu", targetLabel: "File",
                        elementDescription: "File menu", action: .click, key: nil, screenRegion: .menuBar)
        memory.savePlan(GuidePlan(task: "New folder", app: "Finder", steps: [step]), for: "New  Folder")
        memory.saveLabel("New Folder", app: "Finder", step: "new folder item")
        memory.savePick(app: "Finder", stepKey: "k", x: 0.25, y: 0.5)
        let reloaded = GuideMemory(folder: folder)
        XCTAssertEqual(reloaded.plan(for: "new folder")?.steps.first?.targetLabel, "File")
        XCTAssertEqual(reloaded.label(app: "Finder", step: "new folder item"), "New Folder")
        XCTAssertEqual(reloaded.pick(app: "Finder", stepKey: "k")?.relX, 0.25)
        reloaded.forgetPlan("NEW FOLDER")
        XCTAssertNil(GuideMemory(folder: folder).plan(for: "new folder"))
    }

    func testPlanPromptCarriesOnlyTheGroundingItHas() {
        let bare = GuidePrompts.planUser(task: "Empty the bin", screenContext: "", sessionContext: "", userContext: "")
        XCTAssertEqual(bare, "Task: Empty the bin")
        let grounded = GuidePrompts.planUser(task: "Empty the bin", screenContext: "app: Finder\nbtn:Bin",
                                             sessionContext: "", userContext: "Finder is open")
        XCTAssertTrue(grounded.contains("btn:Bin"))
        XCTAssertTrue(grounded.contains("\"Finder is open\""))
        XCTAssertFalse(grounded.contains("LEARNING SESSION"))
        XCTAssertTrue(GuidePrompts.desktopSystem.contains("targetLabel"))
    }

    func testOneFieldRoutesTasksToTheGuideAndQuestionsToTheAnswer() {
        for task in ["make a new folder on the Desktop", "How do I turn on dark mode?", "can you open Safari",
                     "please send this photo on WhatsApp", "show me how to add a chart", "I want to change my wallpaper"] {
            XCTAssertEqual(RequestKind.classify(task), .task, task)
        }
        for question in ["what does this error mean?", "why is the total wrong", "where is the save button",
                         "explain this graph", "is this email a scam?", "can you explain this?", "", "hello"] {
            XCTAssertEqual(RequestKind.classify(question), .ask, question)
        }
    }
}
