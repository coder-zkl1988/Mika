import SwiftUI
import XCTest
@testable import iYoung

@MainActor
final class PeaFaceTests: XCTestCase {
    /// Render the actual SwiftUI canvas. A pose can be correct even when its pixels are clipped.
    private func visibleBounds(size: CGFloat, time: TimeInterval) throws -> CGRect {
        let renderer = ImageRenderer(content: PeaFace(size: size, time: time))
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage)
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        var bounds = CGRect.null
        for y in 0..<image.height {
            let row = y * bitmap.bytesPerRow
            for x in 0..<image.width where pixels[row + 4 * x + 3] >= 128 {
                bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        XCTAssertFalse(bounds.isNull)
        return bounds
    }

    func testWandouRetainsFullSilhouetteWhenDriftingJumpingAndLanding() throws {
        // Full and compact home screens plus a small rendering to catch rounding at icon scale.
        for side: CGFloat in [112, 78, 26] {
            let rest = try visibleBounds(size: side, time: 0)
            let expected = PeaFace.restingFrame(in: side).width * 3
            XCTAssertEqual(rest.width, expected, accuracy: 1)
            XCTAssertEqual(rest.height, expected, accuracy: 1)
            let left = try visibleBounds(size: side, time: 3)
            let right = try visibleBounds(size: side, time: 12.6)
            XCTAssertLessThan(left.minX, rest.minX)
            XCTAssertGreaterThan(right.maxX, rest.maxX)
            XCTAssertEqual(left.width, expected, accuracy: 2)
            XCTAssertEqual(right.width, expected, accuracy: 2)
            let jump = try visibleBounds(size: side, time: 6.66)
            XCTAssertGreaterThan(abs(jump.midY - rest.midY), expected * 0.14)
            XCTAssertGreaterThanOrEqual(jump.height, expected - 1)
            let landing = try visibleBounds(size: side, time: 6.87)
            XCTAssertGreaterThan(landing.width, expected * 1.04)
        }
    }
}
