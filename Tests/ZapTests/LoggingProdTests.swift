import XCTest
@testable import Zap

final class LoggingProdTests: XCTestCase {
    /// log() writes off the caller's thread; after flush() every line is on disk, in order.
    func testLogLinesReachTheFileInOrderAfterFlush() throws {
        let id = UUID().uuidString
        DebugLogger.log("TEST", "first \(id)")
        DebugLogger.log("TEST", "second \(id)")
        DebugLogger.flush()
        let text = try String(contentsOf: DebugLogger.logFileURL, encoding: .utf8)
        let first = try XCTUnwrap(text.range(of: "[TEST] first \(id)"))
        let second = try XCTUnwrap(text.range(of: "[TEST] second \(id)"))
        XCTAssertLessThan(first.lowerBound, second.lowerBound)
    }

    /// A file past the limit moves to events.1.jsonl (replacing the older one); one under it stays put.
    func testEventsFileRotatesPastLimit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("events.jsonl")
        let rotated = dir.appendingPathComponent("events.1.jsonl")
        try "small\n".write(to: url, atomically: true, encoding: .utf8)
        DebugLogger.rotateIfLarge(url, limit: 10)
        XCTAssertFalse(FileManager.default.fileExists(atPath: rotated.path))

        try "older\n".write(to: rotated, atomically: true, encoding: .utf8)
        try "big enough to rotate\n".write(to: url, atomically: true, encoding: .utf8)
        DebugLogger.rotateIfLarge(url, limit: 10)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try String(contentsOf: rotated, encoding: .utf8), "big enough to rotate\n")
    }

    // MARK: - Learned memories stay under their caps

    private func tempFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func savedJSON(_ url: URL) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    /// Past the cap the oldest icon spots go; one from an older file (no date) counts as oldest.
    func testIconMemoryDropsOldestPastCap() throws {
        guard let screen = NSScreen.screens.first else { throw XCTSkip("needs a display") }
        let dir = try tempFolder()
        var seed: [String: Any] = ["finder|c0": ["relX": 0.5, "relY": 0.5, "hash": "0"]]
        for i in 1...IconMemory.cap { seed["finder|c\(i)"] = ["relX": 0.5, "relY": 0.5, "hash": "0", "at": Double(i)] }
        let file = dir.appendingPathComponent("icon_locations.json")
        try JSONSerialization.data(withJSONObject: seed).write(to: file)

        let window = ScreenCoordinates.axFrame(of: screen)
        let image = try XCTUnwrap(CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceGray(),
                                            bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage())
        IconMemory(folder: dir).rememberLocation(app: "Finder", concept: "Trash", axPoint: CGPoint(x: window.midX, y: window.midY),
                                                 window: window, image: image, screen: screen)

        let saved = try savedJSON(file)
        XCTAssertEqual(saved.count, IconMemory.cap)
        XCTAssertNil(saved["finder|c0"])
        XCTAssertNil(saved["finder|c1"])
        XCTAssertNotNil(saved["finder|c2"])
        XCTAssertNotNil(saved["finder|trash"])
    }

    /// Past the cap the oldest picks go; one from an older file ([x, y], no date) counts as oldest.
    func testPickMemoryDropsOldestPastCap() throws {
        let dir = try tempFolder()
        var seed: [String: [Double]] = ["finder|s0": [0.5, 0.5]]
        for i in 1...PickMemory.cap { seed["finder|s\(i)"] = [0.5, 0.5, Double(i)] }
        let file = dir.appendingPathComponent("pick_memory.json")
        try JSONSerialization.data(withJSONObject: seed).write(to: file)
        let window = CGRect(x: 0, y: 0, width: 400, height: 400)
        let memory = PickMemory(folder: dir)
        XCTAssertNotNil(memory.recall(app: "Finder", stepKey: "s0", window: window))  // the older [x, y] form still loads
        memory.remember(app: "Finder", stepKey: "New", axPoint: CGPoint(x: 100, y: 100), window: window)

        let saved = try savedJSON(file)
        XCTAssertEqual(saved.count, PickMemory.cap)
        XCTAssertNil(saved["finder|s0"])
        XCTAssertNil(saved["finder|s1"])
        XCTAssertNotNil(saved["finder|s2"])
        XCTAssertEqual(PickMemory(folder: dir).recall(app: "Finder", stepKey: "New", window: window), CGPoint(x: 100, y: 100))
    }

    /// Plans and labels stop at their caps and keep the one just saved.
    func testGuideMemoryCapsPlansAndLabels() throws {
        let dir = try tempFolder()
        var plans: [String: Any] = [:], labels: [String: String] = [:]
        for i in 0..<GuideMemory.planCap { plans["t\(i)"] = ["task": "t\(i)", "app": "A", "steps": [Any]()] }
        for i in 0..<GuideMemory.labelCap { labels["A|l\(i)"] = "x" }
        let file = dir.appendingPathComponent("memory.json")
        try JSONSerialization.data(withJSONObject: ["plans": plans, "labels": labels, "planRules": GuideMemory.planRules] as [String: Any])
            .write(to: file)

        let memory = GuideMemory(folder: dir)
        memory.savePlan(GuidePlan(task: "New", app: "A", steps: []), for: "New")
        memory.saveLabel("Trash", app: "A", step: "new")

        let saved = try savedJSON(file)
        XCTAssertEqual((saved["plans"] as? [String: Any])?.count, GuideMemory.planCap)
        XCTAssertEqual((saved["labels"] as? [String: Any])?.count, GuideMemory.labelCap)
        let reloaded = GuideMemory(folder: dir)
        XCTAssertNotNil(reloaded.plan(for: "new"))
        XCTAssertEqual(reloaded.label(app: "A", step: "new"), "Trash")
    }

    // MARK: - Unreadable store files are kept aside, not overwritten

    /// Garbage in each store's file is moved to <name>.bad-<seconds> before the store starts empty.
    @MainActor
    func testUnreadableStoreFilesAreMovedAside() throws {
        let garbage = Data("not json {".utf8)
        let cases: [(String, (URL) -> Void)] = [
            ("pick_memory.json", { _ = PickMemory(folder: $0) }),
            ("icon_locations.json", { _ = IconMemory(folder: $0) }),
            ("recent_tasks.json", { _ = RecentTasks(folder: $0) }),
        ]
        for (name, open) in cases {
            let dir = try tempFolder()
            try garbage.write(to: dir.appendingPathComponent(name))
            open(dir)
            let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            XCTAssertFalse(files.contains(name), name)
            let bad = try XCTUnwrap(files.first { $0.hasPrefix("\(name).bad-") }, name)
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(bad)), garbage, name)
        }
    }

    // MARK: - Crash and hang reports

    /// Each report lands as <ms>-<i>.json in a created folder; only the newest `keep` stay, other files are left alone.
    func testDiagnosticsAreSavedAndPrunedToNewest() throws {
        let dir = try tempFolder().appendingPathComponent("diagnostics")
        DebugLogger.saveDiagnostics((0..<12).map { Data("a\($0)".utf8) }, in: dir, keep: 5, now: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(),
                       (7..<12).map { "1000-\($0).json" }.sorted())

        try Data("keep me".utf8).write(to: dir.appendingPathComponent("notes.txt"))
        DebugLogger.saveDiagnostics([Data("b0".utf8), Data("b1".utf8)], in: dir, keep: 5, now: Date(timeIntervalSince1970: 2))
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(files, ["1000-10.json", "1000-11.json", "1000-9.json", "2000-0.json", "2000-1.json", "notes.txt"])
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("2000-1.json")), Data("b1".utf8))
    }
}
