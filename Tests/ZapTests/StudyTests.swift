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
}
