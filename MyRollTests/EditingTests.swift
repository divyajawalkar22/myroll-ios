import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import MyRoll

final class CropTests: XCTestCase {
    func testAWholePhotoCropIsNoCrop() {
        var edit = PhotoEdit()
        edit.crop = CropBox(left: 0.0005, top: 0, right: 1, bottom: 0.9995)
        XCTAssertTrue(edit.normalized.isUnchanged)
    }

    func testShapesFitThePhoto() throws {
        // 16:9 in a square photo: full width, and 9/16 of the height.
        let wide = CropBox.centered(ratio: try XCTUnwrap(CropRatio.wide.ratio(in: CGSize(width: 100, height: 100))))
        XCTAssertEqual(wide.width, 1, accuracy: 0.0001)
        XCTAssertEqual(wide.height, 0.5625, accuracy: 0.0001)
        XCTAssertNil(CropRatio.free.ratio(in: CGSize(width: 4, height: 3)))
        XCTAssertEqual(CropRatio.original.ratio(in: CGSize(width: 4, height: 3)), 1)
    }

    func testPullingACornerKeepsTheShapeInsideThePhoto() {
        let crop = CropBox.from(CGPoint(x: 0.5, y: 0.5), to: CGPoint(x: 2, y: 2), ratio: 2)
        XCTAssertEqual(crop, CropBox(left: 0.5, top: 0.5, right: 1, bottom: 0.75))
    }

    func testMovingStopsAtTheEdge() {
        let moved = CropBox(left: 0.5, top: 0.5, right: 0.9, bottom: 0.9).moved(by: CGPoint(x: 0.5, y: -1))
        XCTAssertEqual(moved.right, 1, accuracy: 0.0001)
        XCTAssertEqual(moved.top, 0, accuracy: 0.0001)
        XCTAssertEqual(moved.width, 0.4, accuracy: 0.0001)
    }

    func testFourTurnsAndTwoFlipsChangeNothing() {
        var edit = PhotoEdit()
        edit.crop = CropBox(left: 0.25, top: 0, right: 0.75, bottom: 0.5)
        edit.straighten = 5
        let start = edit
        edit.rotateClockwise()
        XCTAssertEqual(edit.crop, CropBox(left: 0.5, top: 0.25, right: 1, bottom: 0.75))
        for _ in 0..<3 { edit.rotateClockwise() }
        edit.flip()
        edit.flip()
        XCTAssertEqual(edit, start)
    }

    func testTheFingerPicksTheNearestCornerFirst() {
        let frame = CGRect(x: 100, y: 100, width: 200, height: 200)
        XCTAssertEqual(CropDrag(at: CGPoint(x: 110, y: 95), selection: frame), .topLeft)
        XCTAssertEqual(CropDrag(at: CGPoint(x: 200, y: 200), selection: frame), .move)
        XCTAssertEqual(CropDrag(at: CGPoint(x: 20, y: 20), selection: frame), .create)
    }
}

final class EditHistoryTests: XCTestCase {
    func testOneSliderMovementIsOneStep() {
        var history = EditHistory()
        for value in [0.1, 0.2, 0.3] {
            var next = history.edit
            next[.contrast] = value
            history.preview(next)
        }
        history.endGesture()
        XCTAssertEqual(history.edit[.contrast], 0.3)
        history.undo()
        XCTAssertFalse(history.hasChanges)
        XCTAssertFalse(history.canUndo)
    }

    func testAnUnchangedEditIsNotAStep() {
        var history = EditHistory()
        history.update(PhotoEdit())
        XCTAssertFalse(history.canUndo)
    }
}

/// The pictures themselves, checked against the numbers Android's formulas give.
final class PhotoEditRendererTests: XCTestCase {
    private typealias Pixel = (r: Int, g: Int, b: Int)

    /// 90 by 60. `color` gets positions from the top left corner.
    private func picture(_ color: (Int, Int) -> UInt32) throws -> PhotoEditRenderer.Source {
        let bytes = (0..<90 * 60).flatMap { index -> [UInt8] in
            let value = color(index % 90, index / 90)
            return [UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF), 255]
        }
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try XCTUnwrap(CGImage(
            width: 90, height: 60, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 360, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData)), decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        return try XCTUnwrap(PhotoEditRenderer.Source(CIImage(cgImage: image)))
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> Pixel {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        let start = (y * image.width + x) * 4
        return (Int(bytes[start]), Int(bytes[start + 1]), Int(bytes[start + 2]))
    }

    private func render(_ source: PhotoEditRenderer.Source, _ change: (inout PhotoEdit) -> Void) throws -> CGImage {
        var edit = PhotoEdit()
        change(&edit)
        return try XCTUnwrap(PhotoEditRenderer.render(source, edit))
    }

    private func assert(_ pixel: Pixel, _ r: Int, _ g: Int, _ b: Int, line: UInt = #line) {
        XCTAssertEqual(pixel.r, r, accuracy: 3, "red", line: line)
        XCTAssertEqual(pixel.g, g, accuracy: 3, "green", line: line)
        XCTAssertEqual(pixel.b, b, accuracy: 3, "blue", line: line)
    }

    func testColoursMatchAndroid() throws {
        let source = try picture { _, _ in 0x643C96 } // 100, 60, 150
        assert(try pixel(render(source) { _ in }, 40, 30), 100, 60, 150)
        assert(try pixel(render(source) { $0[.brightness] = 1 }, 40, 30), 157, 111, 215)
        assert(try pixel(render(source) { $0[.contrast] = -1 }, 40, 30), 114, 94, 139)
        assert(try pixel(render(source) { $0[.warmth] = 1 }, 40, 30), 122, 62, 123)
        // Black and white: 75 for each, then a little contrast.
        assert(try pixel(render(source) { $0.filter = .mono }, 40, 30), 72, 72, 72)
        assert(try pixel(render(source) { $0.filter = .cool; $0.filterStrength = 0.5 }, 40, 30), 91, 60, 163)
    }

    func testShadowsLiftDarkColoursMost() throws {
        let dark = try picture { _, _ in 0x555555 }, light = try picture { _, _ in 0xF0F0F0 }
        assert(try pixel(render(dark) { $0[.shadows] = 1 }, 40, 30), 167, 167, 167)
        assert(try pixel(render(light) { $0[.shadows] = 1 }, 40, 30), 242, 242, 242)
    }

    func testSharpeningLeavesFlatAreasAloneAndLiftsEdges() throws {
        let source = try picture { x, _ in x < 45 ? 0x646464 : 0x969696 }
        let image = try render(source) { $0[.sharpen] = 1 }
        assert(try pixel(image, 10, 30), 100, 100, 100)
        assert(try pixel(image, 0, 0), 100, 100, 100)
        XCTAssertGreaterThan(try pixel(image, 45, 30).r, 165)
        XCTAssertLessThan(try pixel(image, 44, 30).r, 85)
    }

    func testTurningFlippingAndCroppingMoveThePicture() throws {
        // Red on the left, blue on the right.
        let source = try picture { x, _ in x < 45 ? 0xFF0000 : 0x0000FF }
        let turned = try render(source) { $0.rotateClockwise() }
        XCTAssertEqual([turned.width, turned.height], [60, 90])
        assert(try pixel(turned, 30, 5), 255, 0, 0)
        assert(try pixel(turned, 30, 85), 0, 0, 255)

        assert(try pixel(render(source) { $0.flip() }, 5, 30), 0, 0, 255)

        let cropped = try render(source) { $0.crop = CropBox(left: 0.5, top: 0, right: 1, bottom: 0.5) }
        XCTAssertEqual([cropped.width, cropped.height], [45, 30])
        assert(try pixel(cropped, 2, 2), 0, 0, 255)
    }

    func testStraighteningLeavesNoEmptyCorners() throws {
        let image = try render(try picture { _, _ in 0xFFFFFF }) { $0.straighten = 20 }
        XCTAssertEqual([image.width, image.height], [90, 60])
        for (x, y) in [(0, 0), (89, 0), (0, 59), (89, 59)] { assert(try pixel(image, x, y), 255, 255, 255) }
    }

    func testVignetteDarkensOnlyTheEdges() throws {
        let image = try render(try picture { _, _ in 0xC8C8C8 }) { $0[.vignette] = 1 }
        assert(try pixel(image, 45, 30), 200, 200, 200)
        XCTAssertLessThan(try pixel(image, 0, 0).r, 60)
    }

    /// A line drawn on a turned and cropped photo lands under the finger, and stays on its spot when the crop is removed.
    func testLinesStayWhereTheyWereDrawn() throws {
        let source = try picture { _, _ in 0x000000 }
        var edit = PhotoEdit()
        edit.rotateClockwise()
        edit.crop = CropBox(left: 0, top: 0, right: 1, bottom: 0.5)
        // Shown at twice its size of 60 by 45, a little to the right.
        let stroke = try XCTUnwrap(MarkupStroke(
            screenPoints: [CGPoint(x: 30, y: 20), CGPoint(x: 50, y: 20)], bounds: CGRect(x: 10, y: 0, width: 120, height: 90),
            source: source.size, edit: edit, screenWidth: 12, color: 0xFFFF00, isHighlighter: false
        ))
        edit.strokes = [stroke]
        assert(try pixel(try XCTUnwrap(PhotoEditRenderer.render(source, edit)), 15, 10), 255, 255, 0)
        edit.crop = nil
        let whole = try XCTUnwrap(PhotoEditRenderer.render(source, edit))
        assert(try pixel(whole, 15, 10), 255, 255, 0)
        assert(try pixel(whole, 15, 30), 0, 0, 0)
    }

    func testEnhanceStretchesAFlatPhoto() throws {
        let enhancement = try XCTUnwrap(PhotoEditRenderer.enhancement(for: picture { x, _ in x < 45 ? 0x282828 : 0xC8C8C8 }))
        XCTAssertEqual(enhancement.blackPoint, 40.0 / 255 * 0.75, accuracy: 0.01)
        XCTAssertEqual(enhancement.whitePoint, 1 - 55.0 / 255 * 0.75, accuracy: 0.01)
        XCTAssertEqual(enhancement.shadowLift, 0)
    }

    /// A sideways camera photo comes out upright, with its date.
    func testTheSavedFileIsUprightAndKeepsItsDate() throws {
        let folder = FileManager.default.temporaryDirectory
        let original = folder.appendingPathComponent("\(UUID().uuidString).jpg"), result = folder.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { [original, result].forEach { try? FileManager.default.removeItem(at: $0) } }
        let plain = try render(try picture { _, _ in 0x808080 }) { _ in }
        let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(original as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, plain, [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05"],
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(writer))

        var edit = PhotoEdit()
        edit[.brightness] = 0.5
        try PhotoEditRenderer.write(edit, of: original, to: result, type: .jpeg)

        let reader = try XCTUnwrap(CGImageSourceCreateWithURL(result as CFURL, nil))
        let details = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(reader, 0, nil) as? [CFString: Any])
        XCTAssertEqual(details[kCGImagePropertyPixelWidth] as? Int, 60)
        XCTAssertEqual(details[kCGImagePropertyPixelHeight] as? Int, 90)
        XCTAssertEqual(details[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        let exif = details[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, "2020:01:02 03:04:05")
    }
}

final class VideoEditTests: XCTestCase {
    func testTrimKeepsAtLeastASecond() {
        var edit = VideoEdit()
        edit.trim(start: 0.95, duration: 10)
        XCTAssertEqual(edit.start, 0.9, accuracy: 0.0001)
        edit = VideoEdit()
        edit.trim(end: 0, duration: 10)
        XCTAssertEqual(edit.end, 0.1, accuracy: 0.0001)
        edit = VideoEdit()
        edit.trim(start: 0.5, duration: 0.5)
        XCTAssertFalse(edit.hasChanges, "A video shorter than a second can't be trimmed")
    }

    func testRotatingKeepsThePictureOnScreen() {
        let size = CGSize(width: 1920, height: 1080)
        let turned = VideoEdit.rotated(.identity, size: size, quarterTurns: 1)
        XCTAssertEqual(CGRect(origin: .zero, size: size).applying(turned), CGRect(x: 0, y: 0, width: 1080, height: 1920))
        // The top left corner moves to the top right.
        XCTAssertEqual(CGPoint.zero.applying(turned), CGPoint(x: 1080, y: 0))
        XCTAssertEqual(VideoEdit.rotated(.identity, size: size, quarterTurns: 0), .identity)
    }

    func testCopiesAreNamedOnce() {
        XCTAssertEqual(EditSaver.copyName("IMG_1"), "IMG_1 (edited)")
        XCTAssertEqual(EditSaver.copyName("IMG_1 (edited)"), "IMG_1 (edited)")
    }
}
