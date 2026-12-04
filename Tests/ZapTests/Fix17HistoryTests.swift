import XCTest
@testable import Zap

@MainActor
final class Fix17HistoryTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// An entry dated `age` seconds ago with a crop file on disk.
    private func entry(age: Double) throws -> HistoryEntry {
        var e = HistoryEntry(app: "a", topic: "t", question: "q", nudge: "n")
        e.date = Date(timeIntervalSinceNow: -age)
        e.imageFile = "\(e.id.uuidString).png"
        try Data("png".utf8).write(to: folder.appendingPathComponent(e.imageFile!))
        return e
    }

    private func cropExists(_ e: HistoryEntry) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(e.imageFile!).path)
    }

    func testUpsertBeyondTheCapDropsTheOldestAndTheirCrops() throws {
        let store = HistoryStore(folder: folder)
        let cap = HistoryStore.cap
        // Oldest first, as they would arrive.
        let all = try (0..<cap + 5).map { try entry(age: Double(cap + 5 - $0)) }
        all.forEach(store.upsert)

        XCTAssertEqual(store.entries.count, cap)
        let kept = Set(store.entries.map(\.id))
        for old in all.prefix(5) {
            XCTAssertFalse(kept.contains(old.id))
            XCTAssertFalse(cropExists(old))
        }
        for recent in all.suffix(cap) {
            XCTAssertTrue(kept.contains(recent.id))
            XCTAssertTrue(cropExists(recent))
        }
        XCTAssertEqual(HistoryStore(folder: folder).entries.count, cap)
    }

    func testRemoveAllEmptiesEntriesAndCropsAndLeavesALoadableFile() throws {
        let store = HistoryStore(folder: folder)
        let all = try (0..<3).map { try entry(age: Double($0)) }
        all.forEach(store.upsert)

        store.removeAll()

        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(all.contains(where: cropExists))
        let data = try Data(contentsOf: folder.appendingPathComponent("doubts.json"))
        XCTAssertEqual(try JSONDecoder().decode([HistoryEntry].self, from: data), [])
        XCTAssertTrue(HistoryStore(folder: folder).entries.isEmpty)
    }

    /// A Retina capture saved 2048 px wide: box, point and scale are in the saved image's pixels.
    func testHarvestGeometryIsInSavedImagePixels() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let json = EvalHarvest.pixelGeometry(screen: screen, axTop: 0, savedWidth: 2048,
                                             axBox: CGRect(x: 144, y: 90, width: 72, height: 45),
                                             axPoint: CGPoint(x: 720, y: 450))
        let scale = 2048.0 / 1440
        XCTAssertEqual(json["scale"] as? Double ?? 0, scale, accuracy: 1e-9)
        XCTAssertEqual(json["box"] as? [Int], [Int(144 * scale), Int(90 * scale), Int(216 * scale), Int(135 * scale)])
        XCTAssertEqual(json["point"] as? [Int], [1024, 640])
    }
}
