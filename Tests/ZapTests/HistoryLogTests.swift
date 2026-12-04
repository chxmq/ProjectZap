import XCTest
@testable import Zap

/// History keeps what was done: each step of a guide's latest run and how it ended, and a
/// question's whole conversation.
@MainActor
final class HistoryLogTests: XCTestCase {
    private var folder: URL!
    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testAStepLineSaysWhatWasDoneAndWhatItTook() {
        XCTAssertEqual(GuidanceEngine.logLine(2, "Click File", how: "you clicked “File”", wrongClicks: 0, rechecks: 0),
                       "2. Click File → you clicked “File”")
        XCTAssertEqual(GuidanceEngine.logLine(3, "Click Save", how: "", wrongClicks: 2, rechecks: 1),
                       "3. Click Save → done (after 2 wrong clicks) (Zap re-checked the screen 1×)")
        XCTAssertEqual(GuidanceEngine.duration(42), "42 s")
        XCTAssertEqual(GuidanceEngine.duration(125), "2 min 5 s")
    }

    func testAStoppedRunKeepsItsStepsAndHowFarItGot() throws {
        let store = HistoryStore(folder: folder)
        let steps = ["Click File", "Click New Folder"]
        store.recordGuide(task: "Make a folder", app: "Finder", steps: steps, from: nil, tested: false, helped: true,
                          finished: false, log: [], outcome: "Started, not finished.")
        store.recordGuide(task: "Make a folder", app: "Finder", steps: steps, from: nil, tested: false, helped: true,
                          finished: false, log: ["1. Click File → you clicked “File”", "2. Click New Folder → stopped here"],
                          outcome: "Stopped at step 2 of 2 after 9 s.")
        let reloaded = HistoryStore(folder: folder).entries
        XCTAssertEqual(reloaded.count, 1, "one entry per task")
        let entry = try XCTUnwrap(reloaded.first)
        XCTAssertEqual(entry.outcome, "Stopped at step 2 of 2 after 9 s.")
        XCTAssertEqual(entry.log, ["1. Click File → you clicked “File”", "2. Click New Folder → stopped here"])
        XCTAssertFalse(entry.solved)
    }

    func testAQuestionsWholeConversationIsKept() throws {
        let store = HistoryStore(folder: folder)
        var entry = HistoryEntry(app: "Excel", topic: "SUM", question: "Why is my total wrong?", nudge: "Look at row 4.")
        entry.thread = ["You: it says #VALUE", "Zap: Row 4 has text in it."]
        store.upsert(entry)
        XCTAssertEqual(HistoryStore(folder: folder).entries.first?.thread, entry.thread)
    }

    func testHistoryFromBeforeTheseFieldsStillLoads() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":0,"app":"Finder","topic":"t","question":"Make a folder","nudge":"Click File","rung":1,"solved":true,"step":0,"due":0,"steps":["Click File"]}]"#
        try Data(old.utf8).write(to: folder.appendingPathComponent("doubts.json"))
        let entry = try XCTUnwrap(HistoryStore(folder: folder).entries.first)
        XCTAssertEqual(entry.steps, ["Click File"])
        XCTAssertNil(entry.log)
    }
}
