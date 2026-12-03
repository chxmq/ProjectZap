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

    // MARK: Learn a task

    func testGeminiBoxMapsOntoTheDisplayInGlobalPoints() throws {
        let rect = try XCTUnwrap(StudyTutor.rect(box: [100, 250, 200, 500], display: display))
        XCTAssertEqual(rect, CGRect(x: 1250, y: 50, width: 250, height: 50))
        XCTAssertNil(StudyTutor.rect(box: [200, 250, 100, 500], display: display))
        XCTAssertNil(StudyTutor.rect(box: [1, 2, 3], display: display))
    }

    func testGuideStepDecodesWithAndWithoutABox() throws {
        let listed = #"{"instruction":"Click File","item_ids":[4],"confidence":0.9,"done":false,"topic":"t","goal":"g"}"#
        XCTAssertNil(try StudyTutor.decode(GuideStep.self, from: listed).box_2d)
        let icon = #"{"instruction":"Click the gear","item_ids":[],"box_2d":[1,2,3,4],"confidence":0.7,"done":false,"topic":"t","goal":"g"}"#
        XCTAssertEqual(try StudyTutor.decode(GuideStep.self, from: icon).box_2d, [1, 2, 3, 4])
    }

    @MainActor
    func testTargetPrefersTheListedItemThenTheBoxAndSkipsGuesses() throws {
        let item = ScreenItem(id: 4, text: "File", rect: CGRect(x: 1010, y: 0, width: 40, height: 20))
        let shot = StudySnapshot(image: try XCTUnwrap(CGImage.blank), screen: NSScreen.screens[0], display: display,
                                 items: [item], appName: "Finder")
        var step = GuideStep(instruction: "i", item_ids: [4], box_2d: [100, 250, 200, 500], confidence: 0.9, done: false, topic: "t", goal: "g")
        XCTAssertEqual(TaskGuide.target(for: step, in: shot), item.rect)
        step.item_ids = [99]
        XCTAssertEqual(TaskGuide.target(for: step, in: shot), CGRect(x: 1250, y: 50, width: 250, height: 50))
        step.confidence = 0.1
        XCTAssertNil(TaskGuide.target(for: step, in: shot))
    }

    @MainActor
    func testSnapKeepsAControlButNotAContainer() {
        let box = CGRect(x: 100, y: 100, width: 20, height: 20)
        let button = CGRect(x: 98, y: 97, width: 28, height: 26)
        XCTAssertEqual(TaskGuide.snap(button, box: box), button)
        XCTAssertEqual(TaskGuide.snap(CGRect(x: 0, y: 90, width: 1200, height: 52), box: box), box)
        XCTAssertEqual(TaskGuide.snap(nil, box: box), box)
    }

    @MainActor
    func testClickNearTheTargetCountsAndTheMouseIsFlipped() {
        let target = CGRect(x: 100, y: 100, width: 40, height: 20)
        XCTAssertTrue(TaskGuide.hit(CGPoint(x: 95, y: 125), target))
        XCTAssertFalse(TaskGuide.hit(CGPoint(x: 60, y: 110), target))
        XCTAssertEqual(TaskGuide.topLeft(CGPoint(x: 10, y: 900), primaryHeight: 1000), CGPoint(x: 10, y: 100))
    }

    @MainActor
    func testSecondHintOnTheSameStepShowsTheBox() {
        let rect = CGRect(x: 0, y: 0, width: 40, height: 20)
        XCTAssertFalse(TaskGuide.sameStep("Click File", rect, as: nil, nil))
        XCTAssertTrue(TaskGuide.sameStep("Click the File menu", rect.offsetBy(dx: 2, dy: 0), as: "Click File", rect))
        XCTAssertFalse(TaskGuide.sameStep("Click New Folder", rect.offsetBy(dx: 0, dy: 60), as: "Click File", rect))
        XCTAssertTrue(TaskGuide.sameStep("Press return", nil, as: "press Return", nil))
        XCTAssertTrue(TaskGuide.grade(boxShown: false))
        XCTAssertFalse(TaskGuide.grade(boxShown: true))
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

private extension CGImage {
    static var blank: CGImage? {
        CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }
}
