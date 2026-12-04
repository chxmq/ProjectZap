import XCTest
@testable import Zap

final class Fix18ImageEncodingTests: XCTestCase {
    /// A 3200x1800 image with detail, so JPEG quality changes the byte count.
    private func syntheticImage() throws -> CGImage {
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 3200, height: 1800, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        for i in 0..<400 {
            ctx.setFillColor(red: CGFloat(i % 7) / 7, green: CGFloat(i % 5) / 5, blue: CGFloat(i % 3) / 3, alpha: 1)
            ctx.fill(CGRect(x: (i * 37) % 3200, y: (i * 53) % 1800, width: 13 + i % 40, height: 9 + i % 30))
        }
        return try XCTUnwrap(ctx.makeImage())
    }

    func testDownscalesToExactPixelWidth() throws {
        let (base64, size) = try XCTUnwrap(ScreenCapturer.compressedJPEGBase64(try syntheticImage(), maxWidth: 1600, quality: 0.85))
        XCTAssertEqual(size, CGSize(width: 1600, height: 900))
        let data = try XCTUnwrap(Data(base64Encoded: base64))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: data))
        XCTAssertEqual(rep.pixelsWide, 1600)
        XCTAssertEqual(rep.pixelsHigh, 900)
    }

    func testHigherQualityGivesMoreBytes() throws {
        let image = try syntheticImage()
        let (low, _) = try XCTUnwrap(ScreenCapturer.compressedJPEGBase64(image, maxWidth: 1600))
        let (high, _) = try XCTUnwrap(ScreenCapturer.compressedJPEGBase64(image, maxWidth: 1600, quality: 0.85))
        XCTAssertGreaterThan(high.count, low.count)
    }
}
