import XCTest
@testable import Zap

/// The eval sends every fixture's screenshot to a model: it must never pick the provider or the
/// user's harvested screenshots on its own.
final class EvalProdTests: XCTestCase {
    private let repo = URL(fileURLWithPath: "/tmp/zap-repo", isDirectory: true)

    func testSkipsWhenNoProviderIsNamed() {
        XCTAssertThrowsError(try EvalTests.choices(["ZAP_EVAL_DIR": "/tmp/x"], repo: repo)) {
            XCTAssertTrue($0 is XCTSkip, "\($0)")
        }
    }

    func testDefaultFixturesAreTheRepoEvalsOnly() throws {
        let c = try EvalTests.choices(["ZAP_EVAL_PROVIDER": "ollama"], repo: repo)
        XCTAssertEqual(c.provider, .ollama)
        XCTAssertEqual(c.folders.map(\.path), [repo.appendingPathComponent("evals").path])
    }

    func testHarvestFolderOnlyWhenNamed() throws {
        let named = "\(EvalHarvest.folder.path):/tmp/more"
        let c = try EvalTests.choices(["ZAP_EVAL_PROVIDER": "ollama", "ZAP_EVAL_FIXTURES": named], repo: repo)
        XCTAssertEqual(c.folders.map(\.path), [EvalHarvest.folder.path, "/tmp/more"])
    }

    /// The run is labelled with the model it asks for: the provider's default unless named, never
    /// whatever an earlier run left in Settings.
    func testModelIsTheNamedOneElseTheProviderDefault() throws {
        XCTAssertEqual(try EvalTests.choices(["ZAP_EVAL_PROVIDER": "anthropic"], repo: repo).model,
                       LLMBackend.anthropic.defaultModel)
        XCTAssertEqual(try EvalTests.choices(["ZAP_EVAL_PROVIDER": "ollama", "ZAP_EVAL_MODEL": "qwen3.8:27b"], repo: repo).model,
                       "qwen3.8:27b")
    }

    /// A target whose centre is off the saved image (the learner clicked on another display) can't
    /// be hit by any model, so it is not harvested. The box wins over the point, as in the eval.
    func testHarvestKeepsOnlyTargetsCentredInTheImage() {
        let size = CGSize(width: 2048, height: 1280)
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let onOtherDisplay = EvalHarvest.pixelGeometry(screen: screen, axTop: 0, savedWidth: 2048,
                                                       axBox: nil, axPoint: CGPoint(x: 1600, y: 300))
        XCTAssertFalse(EvalHarvest.targetInImage(onOtherDisplay, size: size))
        XCTAssertTrue(EvalHarvest.targetInImage(["point": [1024, 640]], size: size))
        XCTAssertFalse(EvalHarvest.targetInImage(["point": [100, -5]], size: size))
        XCTAssertFalse(EvalHarvest.targetInImage(["point": [100, 1280]], size: size))
        XCTAssertFalse(EvalHarvest.targetInImage(["box": [2000, 10, 2200, 50]], size: size))
        XCTAssertTrue(EvalHarvest.targetInImage(["box": [-40, 10, 60, 50]], size: size))
        XCTAssertTrue(EvalHarvest.targetInImage(["box": [10, 10, 60, 50], "point": [3000, 10]], size: size))
        XCTAssertFalse(EvalHarvest.targetInImage([:], size: size))
    }

    /// Harvest is a debug-only opt-in (release builds hard-wire it off); the debug build still reads the flag.
    func testHarvestFollowsTheFlagInDebug() {
        let key = "zap.eval.harvest"
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.set(true, forKey: key)
        XCTAssertTrue(EvalHarvest.isOn)
        UserDefaults.standard.set(false, forKey: key)
        XCTAssertFalse(EvalHarvest.isOn)
    }

    private func step(_ label: String, name: String = "", action: StepAction = .click, key: String? = nil,
                      instruction: String = "") -> Step {
        Step(index: 1, instruction: instruction, findDescription: "", targetLabel: label, elementDescription: "",
             action: action, key: key, screenRegion: .fullScreen, accessibleName: name)
    }

    /// Plan recall counts what a step clicks or presses, as whole words, never the instruction that
    /// echoes the task: "Open Settings to change the wallpaper" has not found Wallpaper.
    func testPlanRecallMatchesWhatAStepPointsAtNotItsInstruction() {
        let echo = step("System Settings", instruction: "Open Settings to change the wallpaper")
        XCTAssertEqual(EvalTests.planRecall([echo], expect: ["wallpaper"]), 0)
        XCTAssertEqual(EvalTests.planRecall([echo, step("Wallpaper")], expect: ["wallpaper"]), 1)
        // Whole words, any case, punctuation ignored.
        XCTAssertEqual(EvalTests.planRecall([step("Bookmarks")], expect: ["bookmark"]), 0)
        XCTAssertEqual(EvalTests.planRecall([step("ADD BOOKMARK…")], expect: ["add bookmark"]), 1)
        XCTAssertEqual(EvalTests.planRecall([step("Add"), step("Bookmark")], expect: ["add bookmark"]), 0)
        // The screen-reader name of an icon, and a key step's key (only a key step's).
        XCTAssertEqual(EvalTests.planRecall([step("", name: "Attach files")], expect: ["attach"]), 1)
        XCTAssertEqual(EvalTests.planRecall([step("", action: .key, key: "return")], expect: ["return"]), 1)
        XCTAssertEqual(EvalTests.planRecall([step("OK", key: "return")], expect: ["return"]), 0)
        // A label with no words matches only itself, not every empty field.
        XCTAssertEqual(EvalTests.planRecall([step("")], expect: ["+"]), 0)
        XCTAssertEqual(EvalTests.planRecall([step("+")], expect: ["+"]), 1)
        // In order: Send before Compose finds Compose only.
        XCTAssertEqual(EvalTests.planRecall([step("Send"), step("Compose")], expect: ["compose", "send"]), 0.5)
        XCTAssertEqual(EvalTests.planRecall([step("Compose"), step("Send")], expect: ["compose", "send"]), 1)
        XCTAssertEqual(EvalTests.planRecall([], expect: []), 1)
    }
}
