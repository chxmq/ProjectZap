import XCTest
@testable import Zap

final class Fix07GuideMemoryTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("memory.json") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func memoryJSON(step: String) -> String {
        #"{"plans": {"new folder": {"task": "New folder", "app": "Finder", "steps": [\#(step)]}}, "labels": {"Finder|k": "New Folder"}, "picks": {"Finder|p": [0.25, 0.5]}, "planRules": \#(GuideMemory.planRules)}"#
    }

    func testStepSavedWithoutTheDefaultedKeysStillLoads() throws {
        let step = #"{"index": 1, "instruction": "Click File", "findDescription": "File menu", "targetLabel": "File", "elementDescription": "File menu", "action": "click", "screenRegion": "menuBar"}"#
        try Data(memoryJSON(step: step).utf8).write(to: file)
        let loaded = GuideMemory(folder: folder).plan(for: "new folder")?.steps.first
        XCTAssertEqual(loaded?.targetLabel, "File")
        XCTAssertEqual(loaded?.targetType, .text)
        XCTAssertEqual(loaded?.autoAdvanceSeconds, 0)
        XCTAssertEqual(loaded?.awaitURL, "")
    }

    func testBrokenPlanKeepsLabelsAndSetsTheFileAside() throws {
        let broken = #"{"index": 1, "findDescription": "File menu", "targetLabel": "File", "elementDescription": "File menu", "action": "click", "screenRegion": "menuBar"}"#
        let original = Data(memoryJSON(step: broken).utf8)
        try original.write(to: file)

        let memory = GuideMemory(folder: folder)
        XCTAssertNil(memory.plan(for: "new folder"))
        XCTAssertEqual(memory.label(app: "Finder", step: "k"), "New Folder")

        let aside = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("memory.json.bad-") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(try XCTUnwrap(aside.first))), original)

        memory.saveLabel("Bold", app: "Pages", step: "b")
        let reloaded = GuideMemory(folder: folder)
        XCTAssertEqual(reloaded.label(app: "Finder", step: "k"), "New Folder")
        XCTAssertEqual(reloaded.label(app: "Pages", step: "b"), "Bold")
    }
}
