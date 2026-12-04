import XCTest
@testable import Zap

@MainActor
final class HistoryProdTests: XCTestCase {
    private var folder: URL!
    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// A typed, spoken or reopened guide has no origin: the answer open at the time stays as it was.
    /// Only "Show me on screen" hands its answer over, and then the guide takes that entry's place.
    func testAGuideTakesOverOnlyTheAnswerItWasStartedFrom() {
        let store = HistoryStore(folder: folder)
        let answer = HistoryEntry(app: "Finder", topic: "Files", question: "What is this icon?", nudge: "It is a folder")
        store.upsert(answer)

        store.recordGuide(task: "Make a new folder", app: "Finder", steps: ["Click File"], from: nil,
                          finished: false)
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries.first { $0.id == answer.id }, answer, "an unrelated answer is left intact")

        store.recordGuide(task: "Rename a file", app: "Finder", steps: ["Click the file"], from: answer.id,
                          finished: false)
        XCTAssertEqual(store.entries.count, 2, "the answer becomes the guide's entry: one entry, not two")
        let taken = store.entries.first { $0.id == answer.id }
        XCTAssertEqual(taken?.question, "Rename a file")
        XCTAssertEqual(taken?.steps, ["Click the file"])
    }

    /// A follow-up saves the open answer again; if the user deleted it or cleared History meanwhile, it stays gone.
    func testAFollowUpDoesNotBringBackADeletedAnswer() {
        let store = HistoryStore(folder: folder)
        var answer = HistoryEntry(app: "Finder", topic: "Files", question: "What is this icon?", nudge: "It is a folder")
        store.upsert(answer)
        answer.thread = ["You: and this?", "Zap: a file"]
        store.update(answer)
        XCTAssertEqual(store.entries, [answer], "an entry still in History is updated")

        store.delete(answer)
        store.update(answer)
        XCTAssertTrue(store.entries.isEmpty, "a deleted entry stays deleted")

        store.upsert(answer)
        store.removeAll()
        store.update(answer)
        XCTAssertTrue(store.entries.isEmpty, "Clear all stays cleared")
        XCTAssertTrue(HistoryStore(folder: folder).entries.isEmpty, "and nothing was saved to disk")
    }

    /// A doubts.json from when entries kept review spacing (rung, step, due) still loads; the next save drops those keys.
    func testHistoryWithTheOldReviewFieldsLoadsAndSavesWithoutThem() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("doubts.json")
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":0,"app":"Finder","topic":"t","question":"Make a folder","nudge":"Click File","rung":3,"solved":true,"step":2,"due":604800,"steps":["Click File"]}]"#
        try Data(old.utf8).write(to: file)
        let store = HistoryStore(folder: folder)
        let entry = try XCTUnwrap(store.entries.first)
        XCTAssertTrue(entry.solved)
        XCTAssertEqual(entry.steps, ["Click File"])

        store.upsert(entry)
        let saved = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])?.first)
        XCTAssertTrue(Set(saved.keys).isDisjoint(with: ["rung", "step", "due"]), "\(saved.keys)")
    }

    /// E5: the guide tests must leave no defaults suite (a plist in ~/Library/Preferences) behind.
    func testGuideTestsLeaveNoPreferencesBehind() throws {
        try GuideTests().testCompletionsAreCountedPerTaskIgnoringCaseAndSpacing()
        XCTAssertTrue((UserDefaults.standard.persistentDomain(forName: GuideTests.suiteName) ?? [:]).isEmpty)
    }
}
