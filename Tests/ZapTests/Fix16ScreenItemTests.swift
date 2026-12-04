import XCTest
@testable import Zap

final class Fix16ScreenItemTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 2000, height: 2000)

    func testBusyScreenKeepsEveryControlInReadingOrder() {
        // 300 OCR cells in a grid below the toolbar, like a spreadsheet.
        let ocr = (0..<300).map { i in
            ("cell \(i)", CGRect(x: 10 + CGFloat(i % 10) * 150, y: 200 + CGFloat(i / 10) * 30, width: 100, height: 20))
        }
        let controls = [("Save", CGRect(x: 300, y: 50, width: 40, height: 20)),
                        ("Bold", CGRect(x: 100, y: 50, width: 40, height: 20)),
                        ("Print", CGRect(x: 1800, y: 1900, width: 40, height: 20))]
        let items = ScreenItems.build(ocr: ocr, controls: controls, display: display)

        for name in ["Save", "Bold", "Print"] {
            XCTAssertTrue(items.contains { $0.text == name }, "\(name) was cut")
        }
        XCTAssertEqual(items.filter { $0.text.hasPrefix("cell") }.count, 220)
        XCTAssertEqual(items.map(\.id), Array(1...items.count))
        XCTAssertEqual(Array(items.prefix(2).map(\.text)), ["Bold", "Save"])
        XCTAssertEqual(items.last?.text, "Print")
    }

    func testControlOverlappingListedLineIsStillDropped() {
        let items = ScreenItems.build(
            ocr: [("Total", CGRect(x: 100, y: 100, width: 100, height: 20))],
            controls: [("Total button", CGRect(x: 102, y: 101, width: 90, height: 18)),
                       ("Help", CGRect(x: 500, y: 100, width: 40, height: 20))],
            display: display)
        XCTAssertEqual(items.map(\.text), ["Total", "Help"])
    }
}
