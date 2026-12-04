import XCTest
@testable import Zap

final class Fix08ClearHistoryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testForgettingAllPlansKeepsLabels() {
        let memory = GuideMemory(folder: folder)
        let step = Step(index: 1, instruction: "Click File", findDescription: "File menu", targetLabel: "File",
                        elementDescription: "File menu", action: .click, key: nil, screenRegion: .menuBar)
        memory.savePlan(GuidePlan(task: "New folder", app: "Finder", steps: [step]), for: "New folder")
        memory.saveLabel("New Folder", app: "Finder", step: "k")

        memory.forgetAllPlans()

        for m in [memory, GuideMemory(folder: folder)] {
            XCTAssertNil(m.plan(for: "new folder"))
            XCTAssertEqual(m.label(app: "Finder", step: "k"), "New Folder")
        }
    }

    func testClearingCompletionsResetsEveryTask() throws {
        let suite = "zap.fix08.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        LearnerProgress.recordCompletion(of: "Make a new folder", defaults: defaults)
        LearnerProgress.recordCompletion(of: "Empty the bin", defaults: defaults)
        LearnerProgress.clear(defaults: defaults)
        XCTAssertEqual(LearnerProgress.completions(of: "Make a new folder", defaults: defaults), 0)
        XCTAssertEqual(LearnerProgress.completions(of: "Empty the bin", defaults: defaults), 0)
    }

    @MainActor
    func testClearingRecentTasksEmptiesTheTrailOnDisk() {
        let recent = RecentTasks(folder: folder)
        recent.recordCompleted(task: "Take a photo in Photo Booth")
        XCTAssertTrue(RecentTasks(folder: folder).contextForPlan().contains("Photo Booth"))

        recent.clear()

        XCTAssertEqual(recent.contextForPlan(), "")
        XCTAssertEqual(RecentTasks(folder: folder).contextForPlan(), "")
    }
}
