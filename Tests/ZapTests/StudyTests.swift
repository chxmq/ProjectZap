import XCTest
@testable import Zap

final class StudyTests: XCTestCase {
    private let display = CGRect(x: 1000, y: 0, width: 1000, height: 500)

    func testVisionBoxIsFlippedIntoGlobalTopLeftSpace() {
        let rect = ScreenItems.globalRect(visionBox: CGRect(x: 0.1, y: 0.8, width: 0.2, height: 0.1), display: display)
        XCTAssertEqual(rect.minX, 1100, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 50, accuracy: 0.001)
        XCTAssertEqual(rect.height, 50, accuracy: 0.001)
    }

    func testItemsAreDeduplicatedFilteredAndNumberedInReadingOrder() {
        let items = ScreenItems.build(
            ocr: [("second", CGRect(x: 1010, y: 100, width: 100, height: 20)),
                  ("first", CGRect(x: 1010, y: 10, width: 100, height: 20)),
                  ("off screen", CGRect(x: 0, y: 0, width: 50, height: 20))],
            controls: [("same as first", CGRect(x: 1012, y: 11, width: 90, height: 18))],
            display: display)
        XCTAssertEqual(items.map(\.text), ["first", "second"])
        XCTAssertEqual(items.map(\.id), [1, 2])
    }

    func testReviewSpacingGrowsAndResets() {
        var doubt = Doubt(app: "a", topic: "t", question: "q", nudge: "n")
        let now = Date(timeIntervalSince1970: 0)
        doubt.review(correct: true, now: now)
        XCTAssertEqual(doubt.due.timeIntervalSince1970, 3 * 86_400)
        doubt.review(correct: true, now: now)
        doubt.review(correct: true, now: now)
        XCTAssertEqual(doubt.due.timeIntervalSince1970, 7 * 86_400)
        doubt.review(correct: false, now: now)
        XCTAssertEqual(doubt.due.timeIntervalSince1970, 86_400)
    }

    func testDiagnosisDecodesFromFencedReply() throws {
        let text = "```json\n{\"item_ids\":[3],\"confidence\":0.9,\"topic\":\"t\",\"question\":\"q\",\"nudge\":\"n\"}\n```"
        XCTAssertEqual(try StudyTutor.decode(Diagnosis.self, from: text).item_ids, [3])
    }

    func testReplyPromptKeepsHistoryScreenAndWithholdsTheAnswerUnlessAsked() {
        let found = Diagnosis(item_ids: [1], confidence: 1, topic: "t", question: "q", nudge: "n")
        let prompt = StudyTutor.replyPrompt("but why?", diagnosis: found,
                                            thread: [Turn(student: "earlier point", tutor: "earlier answer")],
                                            items: [ScreenItem(id: 1, text: "line on screen now", rect: .zero)])
        for part in ["earlier point", "earlier answer", "but why?", "1| line on screen now", "Do NOT state the fix"] {
            XCTAssertTrue(prompt.contains(part), part)
        }
    }

    func testTutorReplyDecodes() throws {
        let text = "{\"reply\":\"r\",\"solved\":true,\"gave_answer\":false,\"item_ids\":[]}"
        XCTAssertTrue(try StudyTutor.decode(TutorReply.self, from: text).solved)
    }

    func testWeakTopicsGroupAndRankRepeats() {
        func doubt(_ topic: String, rung: Int = 1) -> Doubt {
            var d = Doubt(app: "a", topic: topic, question: "q", nudge: "n")
            d.rung = rung
            return d
        }
        let weak = DoubtStore.weakTopics([doubt("Recursion", rung: 3), doubt("loop bounds"), doubt("Loop bounds", rung: 3), doubt("Seen once")])
        XCTAssertEqual(weak, [WeakTopic(topic: "loop bounds", count: 2, solutions: 1),
                              WeakTopic(topic: "Recursion", count: 1, solutions: 1)])
    }

    @MainActor
    func testReadAloudLanguageFollowsTheScript() {
        XCTAssertEqual(ContextPipeline.detectLanguageFromText("ಈ ಸಾಲನ್ನು ನೋಡಿ", fallback: "en-IN"), "kn-IN")
        XCTAssertEqual(ContextPipeline.detectLanguageFromText("इस लाइन को देखो", fallback: "en-IN"), "hi-IN")
        XCTAssertEqual(ContextPipeline.detectLanguageFromText("Look at this line", fallback: "en-IN"), "en-IN")
    }

    func testDebugKeyFileRoundTripsAndIsPrivate() throws {
        let real = KeychainHelper.file
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        KeychainHelper.file = folder.appendingPathComponent("keys.json")
        defer { KeychainHelper.file = real; try? FileManager.default.removeItem(at: folder) }
        try KeychainHelper.set("one", for: "a")
        try KeychainHelper.set("two", for: "b")
        try KeychainHelper.delete("a")
        XCTAssertNil(KeychainHelper.get("a"))
        XCTAssertEqual(KeychainHelper.get("b"), "two")
        let mode = try FileManager.default.attributesOfItem(atPath: KeychainHelper.file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        try Data("not json".utf8).write(to: KeychainHelper.file)
        XCTAssertThrowsError(try KeychainHelper.set("three", for: "c"))
    }

    func testSpokenNextStepMatchesTheState() {
        XCTAssertTrue(StudySession.nextStep(solved: true, boxed: true).contains("Next doubt"))
        XCTAssertTrue(StudySession.nextStep(solved: false, boxed: true).contains("orange box"))
        XCTAssertFalse(StudySession.nextStep(solved: false, boxed: false).contains("orange box"))
        XCTAssertFalse(StudySession.nextStep(solved: false, boxed: false, direct: true).contains("check it"))
    }

    func testOnlyABareHelloCountsAsAGreeting() {
        for text in ["hi", "Hello!", "hey there", "hi zap"] { XCTAssertTrue(StudySession.isGreeting(text), text) }
        for text in ["", "hi how do I shut down", "history of Rome", "hey why does this loop fail"] {
            XCTAssertFalse(StudySession.isGreeting(text), text)
        }
    }

    func testCropStaysInsideDisplay() {
        let area = DoubtStore.cropArea(around: CGRect(x: 1990, y: 490, width: 10, height: 10), in: display)
        XCTAssertTrue(display.contains(area))
    }

    @MainActor
    func testUnreadableLogIsSetAsideNotOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("not json".utf8).write(to: folder.appendingPathComponent("doubts.json"))
        let store = DoubtStore(folder: folder)
        store.upsert(Doubt(app: "a", topic: "t", question: "q", nudge: "n"))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("doubts-unreadable-") })
        XCTAssertEqual(DoubtStore(folder: folder).doubts.count, 1)
    }

    func testDoubtWithoutStepsStillDecodesAndATaskKeepsThem() throws {
        let plain = try JSONEncoder().encode(Doubt(app: "a", topic: "t", question: "q", nudge: "n"))
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("steps"))
        XCTAssertNil(try JSONDecoder().decode(Doubt.self, from: plain).steps)
        var task = Doubt(app: "Finder", topic: "t", question: "q", nudge: "n")
        task.steps = ["Click File", "Click New Folder"]
        XCTAssertEqual(try JSONDecoder().decode(Doubt.self, from: JSONEncoder().encode(task)).steps?.count, 2)
    }
}
