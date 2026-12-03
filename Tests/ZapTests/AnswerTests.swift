import XCTest
@testable import Zap

final class AnswerTests: XCTestCase {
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
        var doubt = HistoryEntry(app: "a", topic: "t", question: "q", nudge: "n")
        let now = Date(timeIntervalSince1970: 0)
        doubt.review(correct: true, now: now)
        XCTAssertEqual(doubt.due.timeIntervalSince1970, 3 * 86_400)
        doubt.review(correct: true, now: now)
        doubt.review(correct: true, now: now)
        XCTAssertEqual(doubt.due.timeIntervalSince1970, 7 * 86_400)
        doubt.review(correct: false, now: now)
        XCTAssertEqual(doubt.due.timeIntervalSince1970, 86_400)
    }

    func testAnswerDecodesFromFencedReply() throws {
        let text = "```json\n{\"item_ids\":[3],\"confidence\":0.9,\"topic\":\"t\",\"question\":\"q\",\"nudge\":\"n\"}\n```"
        XCTAssertEqual(try AnswerTutor.decode(ScreenAnswer.self, from: text).item_ids, [3])
    }

    func testReplyPromptKeepsHistoryScreenAndWithholdsTheAnswerUnlessAsked() {
        let found = ScreenAnswer(item_ids: [1], confidence: 1, topic: "t", question: "q", nudge: "n")
        let prompt = AnswerTutor.replyPrompt("but why?", diagnosis: found,
                                            thread: [Turn(student: "earlier point", tutor: "earlier answer")],
                                            items: [ScreenItem(id: 1, text: "line on screen now", rect: .zero)])
        for part in ["Doubt: q", "earlier point", "earlier answer", "but why?", "1| line on screen now", "Do NOT state the fix"] {
            XCTAssertTrue(prompt.contains(part), part)
        }
    }

    func testFollowUpReplyDecodes() throws {
        let text = "{\"reply\":\"r\",\"solved\":true,\"gave_answer\":false,\"item_ids\":[]}"
        XCTAssertTrue(try AnswerTutor.decode(FollowUpReply.self, from: text).solved)
    }

    @MainActor
    func testReadAloudLanguageFollowsTheScript() {
        XCTAssertEqual(AnswerSession.speechLanguage(for: "ಈ ಸಾಲನ್ನು ನೋಡಿ"), "kn-IN")
        XCTAssertEqual(AnswerSession.speechLanguage(for: "इस लाइन को देखो"), "hi-IN")
        XCTAssertEqual(AnswerSession.speechLanguage(for: "Look at this line"), "en-IN")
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
        XCTAssertTrue(AnswerSession.nextStep(solved: true, boxed: true) == "Well done.")
        XCTAssertTrue(AnswerSession.nextStep(solved: false, boxed: true).contains("highlighted"))
        XCTAssertFalse(AnswerSession.nextStep(solved: false, boxed: false).contains("highlighted"))
        XCTAssertFalse(AnswerSession.nextStep(solved: false, boxed: false, direct: true).contains("check it"))
    }

    func testOnlyABareHelloCountsAsAGreeting() {
        for text in ["hi", "Hello!", "hey there", "hi zap"] { XCTAssertTrue(AnswerSession.isGreeting(text), text) }
        for text in ["", "hi how do I shut down", "history of Rome", "hey why does this loop fail"] {
            XCTAssertFalse(AnswerSession.isGreeting(text), text)
        }
    }

    func testCropStaysInsideDisplay() {
        let area = HistoryStore.cropArea(around: CGRect(x: 1990, y: 490, width: 10, height: 10), in: display)
        XCTAssertTrue(display.contains(area))
    }

    @MainActor
    func testUnreadableLogIsSetAsideNotOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("not json".utf8).write(to: folder.appendingPathComponent("doubts.json"))
        let store = HistoryStore(folder: folder)
        store.upsert(HistoryEntry(app: "a", topic: "t", question: "q", nudge: "n"))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("doubts-unreadable-") })
        XCTAssertEqual(HistoryStore(folder: folder).entries.count, 1)
    }

    func testHistoryEntryWithoutStepsStillDecodesAndATaskKeepsThem() throws {
        let plain = try JSONEncoder().encode(HistoryEntry(app: "a", topic: "t", question: "q", nudge: "n"))
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("steps"))
        XCTAssertNil(try JSONDecoder().decode(HistoryEntry.self, from: plain).steps)
        var task = HistoryEntry(app: "Finder", topic: "t", question: "q", nudge: "n")
        task.steps = ["Click File", "Click New Folder"]
        XCTAssertEqual(try JSONDecoder().decode(HistoryEntry.self, from: JSONEncoder().encode(task)).steps?.count, 2)
    }
}
