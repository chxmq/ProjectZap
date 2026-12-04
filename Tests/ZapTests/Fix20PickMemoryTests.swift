import XCTest
@testable import Zap

final class Fix20PickMemoryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testAPickIsRecalledByAFreshInstanceFromItsOwnFile() throws {
        let window = CGRect(x: 100, y: 100, width: 400, height: 200)
        PickMemory(folder: folder).remember(app: "Finder", stepKey: "Empty", axPoint: CGPoint(x: 200, y: 200), window: window)
        let moved = CGRect(x: 0, y: 0, width: 800, height: 400)
        XCTAssertEqual(PickMemory(folder: folder).recall(app: "finder", stepKey: "empty", window: moved), CGPoint(x: 200, y: 200))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("pick_memory.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("memory.json").path))
    }

    func testAnOldMemoryFileWithPicksStillLoadsItsLabels() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"{"plans": {}, "labels": {"Finder|k": "New Folder"}, "picks": {"Finder|p": [0.25, 0.5]}, "planRules": \#(GuideMemory.planRules)}"#
        try Data(old.utf8).write(to: folder.appendingPathComponent("memory.json"))
        XCTAssertEqual(GuideMemory(folder: folder).label(app: "Finder", step: "k"), "New Folder")
    }
}
