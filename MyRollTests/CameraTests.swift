import AVFoundation
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import MyRoll

final class CameraOptionsTests: XCTestCase {
    private func emptyDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "camera-tests-\(UUID().uuidString)"))
    }

    func testSettingsAreRemembered() throws {
        let defaults = try emptyDefaults()
        XCTAssertEqual(CameraSettings.load(from: defaults), CameraSettings())
        var settings = CameraSettings()
        settings.aspect = .ratio16x9
        settings.frameLines = .classic
        settings.shutter = 250
        settings.front = true
        settings.save(to: defaults)
        XCTAssertEqual(CameraSettings.load(from: defaults), settings)

        let fresh = settings.reset()
        XCTAssertEqual(fresh.aspect, .ratio3x4)
        XCTAssertFalse(fresh.isManual)
        XCTAssertTrue(fresh.front, "Reset doesn't switch the camera")
    }

    func testImpossibleSavedValuesAreRepaired() throws {
        let defaults = try emptyDefaults()
        var settings = CameraSettings()
        settings.temperature = 900
        settings.tint = -80
        settings.shutter = 7
        settings.save(to: defaults)
        let loaded = CameraSettings.load(from: defaults)
        XCTAssertEqual(loaded.temperature, 100)
        XCTAssertEqual(loaded.tint, -50)
        XCTAssertEqual(loaded.shutter, 0)
    }

    func testEachAspectIsCutFromTheMiddle() {
        let sensor = CGSize(width: 3000, height: 4000)
        func cut(_ aspect: CameraAspect, _ scale: Double = 1) -> CGRect {
            SavedRegion(frameWidth: 3000, frameHeight: 4000, ratio: aspect.ratio, scale: scale).pixels(in: sensor)
        }
        XCTAssertEqual(cut(.ratio3x4), CGRect(x: 0, y: 0, width: 3000, height: 4000))
        XCTAssertEqual(cut(.ratio9x16), CGRect(x: 375, y: 0, width: 2250, height: 4000))
        XCTAssertEqual(cut(.ratio1x1), CGRect(x: 0, y: 500, width: 3000, height: 3000))
        XCTAssertEqual(cut(.ratio4x3), CGRect(x: 0, y: 875, width: 3000, height: 2250))
        XCTAssertEqual(cut(.ratio1x1, 0.5), CGRect(x: 750, y: 1250, width: 1500, height: 1500))
        XCTAssertTrue(SavedRegion(frameWidth: 3000, frameHeight: 4000, ratio: 0.75).isWhole)
    }

    func testFrameLinesMatchALongerLens() {
        XCTAssertEqual(FrameLines.off.scale(baseFocal: 26, zoom: 1), 1)
        XCTAssertEqual(FrameLines.classic.scale(baseFocal: 26, zoom: 1), 26.0 / 35, accuracy: 0.0001)
        XCTAssertEqual(FrameLines.classic.scale(baseFocal: 26, zoom: 2), 1, "Already closer than 35 mm")
        XCTAssertEqual(FrameLines.off.next, .wide)
        XCTAssertEqual(FrameLines.normal.next, .off)
    }

    func testManualExposureKeepsTheBrightness() throws {
        let limits = ExposureLimits(shortest: 1.0 / 8000, longest: 1.0 / 3, lowestISO: 50, highestISO: 3000)
        XCTAssertNil(ManualExposure.make(shutter: 0, iso: 0, autoSeconds: 0.01, autoISO: 100, limits: limits))

        // 1/60 at ISO 120 is as bright as 1/125 at ISO 250.
        let fast = try XCTUnwrap(ManualExposure.make(shutter: 125, iso: 0, autoSeconds: 1.0 / 60, autoISO: 120, limits: limits))
        XCTAssertEqual(fast.seconds, 1.0 / 125, accuracy: 0.00001)
        XCTAssertEqual(fast.iso, 250, accuracy: 0.1)

        // In the dark an automatic shutter stops at 1/15.
        let dark = try XCTUnwrap(ManualExposure.make(shutter: 0, iso: 100, autoSeconds: 1.0 / 20, autoISO: 1600, limits: limits))
        XCTAssertEqual(dark.seconds, 1.0 / 15, accuracy: 0.00001)

        // Never outside what the lens can do, because iOS closes the app for that.
        let bright = try XCTUnwrap(ManualExposure.make(shutter: 4, iso: 3200, autoSeconds: 1, autoISO: 100, limits: limits))
        XCTAssertEqual(bright.iso, 3000)
        XCTAssertFalse(limits.isos.contains(3200))
        XCTAssertEqual(limits.shutters.count, ManualSteps.shutters.count)
    }

    func testVideoSizesAndQuality() {
        XCTAssertEqual(VideoSize.make(for: CGSize(width: 1080, height: 1920)), CGSize(width: 1080, height: 1920))
        XCTAssertEqual(VideoSize.make(for: CGSize(width: 3024, height: 4032)), CGSize(width: 1440, height: 1920))
        XCTAssertEqual(VideoSize.make(for: CGSize(width: 801, height: 801)).width.truncatingRemainder(dividingBy: 2), 0)
        XCTAssertEqual(VideoSize.bitRate(for: CGSize(width: 1080, height: 1920), fps: 30), 12_441_600)
        XCTAssertEqual(VideoSize.bitRate(for: CGSize(width: 1080, height: 1920), fps: 60), 17_418_240)
    }

    func testTheVideoFormatFitsTheShapeAndSpeed() {
        let formats = [
            VideoFormat(width: 1280, height: 720, fastest: 60, fieldOfView: 70), VideoFormat(width: 1920, height: 1080, fastest: 240, fieldOfView: 70),
            VideoFormat(width: 1920, height: 1080, fastest: 60, fieldOfView: 70), VideoFormat(width: 3840, height: 2160, fastest: 60, fieldOfView: 70),
            VideoFormat(width: 1920, height: 1440, fastest: 30, fieldOfView: 70),
        ]
        XCTAssertEqual(VideoFormat.best(in: formats, wide: true, fps: 60), 2)
        XCTAssertEqual(VideoFormat.best(in: formats, wide: false, fps: 30), 4)
        XCTAssertNil(VideoFormat.best(in: formats, wide: false, fps: 60))
    }

    func testTheLevelWorksUprightAndSideways() {
        XCTAssertTrue(LevelReading(x: 0, y: -1, z: 0).isLevel)
        XCTAssertTrue(LevelReading(x: -1, y: 0, z: 0).isLevel)
        let tilted = LevelReading(x: -sin(5 * Double.pi / 180), y: -cos(5 * Double.pi / 180), z: 0)
        XCTAssertEqual(tilted.tilt, 5, accuracy: 0.001)
        XCTAssertFalse(tilted.isLevel)
        XCTAssertTrue(LevelReading(x: 0, y: 0, z: -1).isFlat)
    }

    func testSidewaysPicturesAreTurnedUpright() {
        XCTAssertEqual(CameraModel.quarterTurns(angle: 90, isMirrored: false), 0)
        XCTAssertEqual(CameraModel.quarterTurns(angle: 180, isMirrored: false), 1)
        XCTAssertEqual(CameraModel.quarterTurns(angle: 0, isMirrored: false), 3)
        XCTAssertEqual(CameraModel.quarterTurns(angle: 0, isMirrored: true), 1)
    }

    /// Apple's rule 4.10: the camera itself is never for sale.
    func testLockedToolsStayOffAndAreRemembered() {
        var settings = CameraSettings()
        settings.shutter = 250
        settings.temperature = 40
        settings.dateStamp = true
        settings.frameLines = .normal
        settings.aspect = .ratio1x1
        XCTAssertEqual(settings.allowed(isPro: true, needingPro: Set(CameraTool.allCases)), settings)
        XCTAssertEqual(settings.allowed(isPro: false, needingPro: []), settings)
        let free = settings.allowed(isPro: false, needingPro: Set(CameraTool.allCases))
        XCTAssertFalse(free.isManual)
        XCTAssertTrue(CameraLook(free).isPlain)
        XCTAssertEqual(free.frameLines, .off)
        XCTAssertEqual(free.aspect, .ratio1x1)
    }
}

final class CameraZoomTests: XCTestCase {
    private let pro = CameraZoom.lenses([.ultraWide, .wide, .telephoto], switchOvers: [2, 10])

    func testOnlyRealLensesGetAChip() {
        XCTAssertEqual(pro.map(\.factor), [0.5, 1, 5])
        XCTAssertEqual(CameraZoom.stops(pro, maximum: 25), [0.5, 1, 2, 5])
        let two = CameraZoom.lenses([.ultraWide, .wide], switchOvers: [2])
        XCTAssertEqual(CameraZoom.stops(two, maximum: 10), [0.5, 1, 2])
        let one = CameraZoom.lenses([.wide], switchOvers: [])
        XCTAssertEqual(CameraZoom.stops(one, maximum: 10), [1, 2])
        let old = CameraZoom.lenses([.wide, .telephoto], switchOvers: [2])
        XCTAssertEqual(CameraZoom.stops(old, maximum: 10), [1, 2])
    }

    func testTheLensThatTakesThePicture() {
        XCTAssertEqual(CameraZoom.lens(for: 0.9, in: pro)?.kind, .ultraWide)
        XCTAssertEqual(CameraZoom.lens(for: 1, in: pro)?.kind, .wide)
        XCTAssertEqual(CameraZoom.lens(for: 6, in: pro)?.kind, .telephoto)
        XCTAssertEqual(CameraZoom.maximum(pro, device: 100), 25)
        XCTAssertEqual(CameraZoom.maximum([CameraLens(kind: .wide, factor: 1)], device: 4), 4)
    }

    func testLabels() {
        XCTAssertEqual(CameraZoom.label(1), "1×")
        XCTAssertEqual(CameraZoom.label(2.44), "2.4×")
        XCTAssertEqual([0.5, 1, 2, 5].map(CameraZoom.chipLabel), [".5", "1×", "2", "5"])
        XCTAssertEqual(CameraZoom.activeStop([0.5, 1, 2], zoom: 1.6), 2)
    }

    func testTheDial() {
        XCTAssertEqual(CameraZoom.dragged(from: 1, by: -90, minimum: 0.5, maximum: 10), 2, accuracy: 0.0001)
        XCTAssertEqual(CameraZoom.dragged(from: 1, by: 900, minimum: 0.5, maximum: 10), 0.5)
        let ticks = CameraZoom.ticks(minimum: 0.5, maximum: 10)
        XCTAssertEqual(ticks.first, CameraZoom.Tick(zoom: 0.5, isMajor: true, label: ".5"))
        XCTAssertEqual(ticks.last, CameraZoom.Tick(zoom: 10, isMajor: true, label: "10"))
        XCTAssertEqual(ticks.filter(\.isMajor).count, 11)
    }

    func testTheMainLensInMillimeters() throws {
        XCTAssertEqual(try XCTUnwrap(CameraZoom.equivalentFocal(fieldOfView: 67.3)), 26, accuracy: 0.2)
        XCTAssertNil(CameraZoom.equivalentFocal(fieldOfView: 0))
    }
}

/// The look, checked against the numbers Android's formulas give.
final class CameraLookTests: XCTestCase {
    private typealias Pixel = (r: Int, g: Int, b: Int)

    /// `color` gets positions from the top left corner.
    private func picture(_ width: Int, _ height: Int, _ color: (Int, Int) -> UInt32) throws -> CIImage {
        let bytes = (0..<width * height).flatMap { index -> [UInt8] in
            let value = color(index % width, index / width)
            return [UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF), 255]
        }
        let image = try XCTUnwrap(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData)), decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        return CIImage(cgImage: image)
    }

    /// Every pixel, row by row from the top.
    private func pixels(_ image: CIImage) throws -> (all: [Pixel], width: Int, height: Int) {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let drawn = try XCTUnwrap(CameraRenderer.context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space))
        let width = drawn.width, height = drawn.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let all = stride(from: 0, to: bytes.count, by: 4).map { start -> Pixel in
            (r: Int(bytes[start]), g: Int(bytes[start + 1]), b: Int(bytes[start + 2]))
        }
        return (all, width, height)
    }

    private func assert(_ pixel: Pixel, _ r: Int, _ g: Int, _ b: Int, line: UInt = #line) {
        XCTAssertEqual(pixel.r, r, accuracy: 3, "red", line: line)
        XCTAssertEqual(pixel.g, g, accuracy: 3, "green", line: line)
        XCTAssertEqual(pixel.b, b, accuracy: 3, "blue", line: line)
    }

    func testTemperatureAndToneMatchAndroid() throws {
        XCTAssertEqual(CameraLook().gains, [1, 1, 1])
        let gains = CameraLook(temperature: 100, tint: 50).gains
        XCTAssertEqual(gains[0], 1.323, accuracy: 0.0001)
        XCTAssertEqual(gains[1], 0.84, accuracy: 0.0001)
        XCTAssertEqual(gains[2], 0.777, accuracy: 0.0001)
        XCTAssertEqual([-100, 0, 100].map(CameraLook.kelvin), [2500, 5600, 9500])

        let source = try picture(8, 8) { _, _ in 0x643C96 } // 100, 60, 150
        assert(try pixels(CameraRenderer.tone(source, CameraLook())).all[20], 100, 60, 150)
        assert(try pixels(CameraRenderer.tone(source, CameraLook(temperature: 100))).all[20], 126, 60, 111)
        assert(try pixels(CameraRenderer.tone(source, CameraLook(tint: -50))).all[20], 95, 70, 143)
        let bright = try picture(8, 8) { _, _ in 0xF0F0F0 }
        XCTAssertEqual(try pixels(CameraRenderer.tone(bright, CameraLook(temperature: 100))).all[20].r, 255, accuracy: 1)
    }

    func testCropAndTurn() throws {
        // Red, green, blue and white quarters.
        let source = try picture(40, 80) { x, y in y < 40 ? (x < 20 ? 0xFF0000 : 0x00FF00) : (x < 20 ? 0x0000FF : 0xFFFFFF) }
        let square = try pixels(CameraRenderer.crop(source, ratio: 1, scale: 1))
        XCTAssertEqual([square.width, square.height], [40, 40])
        assert(square.all[5 * 40 + 5], 255, 0, 0)
        assert(square.all[35 * 40 + 35], 255, 255, 255)

        // A quarter turn clockwise moves the top left corner to the top right.
        let turned = try pixels(CameraRenderer.turned(source, quarterTurns: 1))
        XCTAssertEqual([turned.width, turned.height], [80, 40])
        assert(turned.all[5 * 80 + 75], 255, 0, 0)
        assert(turned.all[5 * 80 + 5], 0, 0, 255)

        let small = try pixels(CameraRenderer.resized(source, to: CGSize(width: 20, height: 40)))
        XCTAssertEqual([small.width, small.height], [20, 40])
        assert(small.all[5 * 20 + 5], 255, 0, 0)
    }

    func testTheDateSitsInTheBottomRightCorner() throws {
        var calendar = Calendar(identifier: .buddhist)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        // 4 December 2026, 20:00 in London is already the 5th in India.
        XCTAssertEqual(CameraLook.stampText(Date(timeIntervalSince1970: 1_796_414_400), calendar: calendar), "’26 12 05")

        let size = CGSize(width: 600, height: 800)
        let source = try picture(600, 800) { _, _ in 0x000000 }
        let result = try pixels(CameraRenderer.add(CameraRenderer.stamp("’26 12 05", in: size), to: source))
        XCTAssertEqual([result.width, result.height], [600, 800])
        let lit = result.all.indices.filter { result.all[$0].r > 200 }
        XCTAssertGreaterThan(lit.count, 200)
        XCTAssertTrue(lit.allSatisfy { $0 % 600 > 300 && $0 / 600 > 700 })
        let brightest = try XCTUnwrap(lit.map { result.all[$0] }.max { $0.r < $1.r })
        XCTAssertGreaterThan(brightest.r, brightest.g)
        XCTAssertGreaterThan(brightest.g, brightest.b)
    }
}

/// A photo is never lost and never saved twice.
final class CameraSaverTests: XCTestCase {
    private final class FakeLibrary: ShotLibrary, @unchecked Sendable {
        enum Behavior { case works, fails, savesButReportsAnError }
        var canSave = true
        var behavior = Behavior.works
        private(set) var saved: [(id: String, name: String, data: Data)] = []

        func contains(_ assetID: String) async -> Bool { saved.contains { $0.id == assetID } }

        func save(_ file: URL, name: String, recipe: ShotRecipe, willSave: @escaping @Sendable (String) -> Void) async throws -> String {
            let id = UUID().uuidString
            willSave(id)
            if behavior == .fails { throw ShotError.notSaved }
            saved.append((id: id, name: name, data: try Data(contentsOf: file)))
            if behavior == .savesButReportsAnError { throw ShotError.notSaved }
            return id
        }
    }

    private var folder = ShotFolder(root: FileManager.default.temporaryDirectory)
    private var library = FakeLibrary()

    override func setUp() {
        folder = ShotFolder(root: FileManager.default.temporaryDirectory.appendingPathComponent("shots-\(UUID().uuidString)", isDirectory: true))
        library = FakeLibrary()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder.root) }

    /// 90 by 120, like a photo from the camera.
    private func photo() throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 120), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 90, height: 120))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
    }

    func testAnUnchangedPhotoIsSavedAsTheCameraMadeIt() async throws {
        let saver = CameraSaver(folder: folder, library: library), data = try photo()
        let result = try await saver.savePhoto(data, ShotRecipe(isVideo: false))
        let saved = try XCTUnwrap(library.saved.first)
        XCTAssertEqual(result, .saved(assetID: saved.id))
        XCTAssertEqual(saved.data, data)
        XCTAssertTrue(saved.name.hasPrefix("MyRoll_") && saved.name.hasSuffix(".jpeg") || saved.name.hasSuffix(".jpg"), saved.name)
        let left = await saver.waitingCount
        XCTAssertEqual(left, 0)
    }

    func testTheAspectAndLookAreInTheSavedPhoto() async throws {
        let saver = CameraSaver(folder: folder, library: library)
        var recipe = ShotRecipe(isVideo: false)
        recipe.ratio = 1
        recipe.look = CameraLook(temperature: 50, stamp: "’26 12 05")
        _ = try await saver.savePhoto(try photo(), recipe)
        let saved = try XCTUnwrap(library.saved.first)
        XCTAssertEqual(UIImage(data: saved.data)?.size, CGSize(width: 90, height: 90))
    }

    func testAPhotoThatCannotBeSavedIsKeptAndTriedAgain() async throws {
        let saver = CameraSaver(folder: folder, library: library), data = try photo()
        library.behavior = .fails
        let first = try await saver.savePhoto(data, ShotRecipe(isVideo: false))
        XCTAssertEqual(first, .waiting)
        let kept = await saver.waitingCount
        XCTAssertEqual(kept, 1)

        // Also after MyRoll was closed and opened again.
        library.behavior = .works
        let later = CameraSaver(folder: folder, library: library)
        let saved = await later.retryWaiting()
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(library.saved.map { $0.data }, [data])
        let left = await later.waitingCount
        XCTAssertEqual(left, 0)
    }

    func testAPhotoThatIsAlreadyInApplePhotosIsNotSavedTwice() async throws {
        let saver = CameraSaver(folder: folder, library: library)
        library.behavior = .savesButReportsAnError
        _ = try await saver.savePhoto(try photo(), ShotRecipe(isVideo: false))
        library.behavior = .works
        await saver.retryWaiting()
        XCTAssertEqual(library.saved.count, 1)
        let left = await saver.waitingCount
        XCTAssertEqual(left, 0)
    }

    func testWithoutPhotoAccessThePhotoWaits() async throws {
        let saver = CameraSaver(folder: folder, library: library)
        library.canSave = false
        let result = try await saver.savePhoto(try photo(), ShotRecipe(isVideo: false))
        XCTAssertEqual(result, .waiting)
        await saver.retryWaiting()
        let kept = await saver.waitingCount
        XCTAssertEqual(kept, 1)
    }

    func testAVideoWithoutPicturesLeavesNothingBehind() async throws {
        let saver = CameraSaver(folder: folder, library: library), recipe = ShotRecipe(isVideo: true)
        _ = try await saver.beginVideo(recipe)
        let result = await saver.finishVideo(recipe.id)
        XCTAssertEqual(result, .empty)
        let left = await saver.waitingCount
        XCTAssertEqual(left, 0)
    }

    func testFreeSpace() {
        XCTAssertTrue(FreeSpace.has(FreeSpace.forPhoto, free: FreeSpace.forPhoto))
        XCTAssertFalse(FreeSpace.has(FreeSpace.forVideo, free: FreeSpace.forPhoto))
        XCTAssertTrue(FreeSpace.has(FreeSpace.forVideo, free: nil), "An unknown amount doesn't block the camera")
    }

    /// A video taken sideways: cut to 9:16, turned, and playable.
    func testAVideoIsWrittenAndSaved() async throws {
        let saver = CameraSaver(folder: folder, library: library), recipe = ShotRecipe(isVideo: true)
        let file = try await saver.beginVideo(recipe)
        let plan = MoviePlan(file: file, ratio: 9.0 / 16, scale: 1, quarterTurns: 1, fps: 30, stamp: "’26 12 05")
        let writer = try MovieWriter(plan, frame: CGSize(width: 480, height: 640), soundSettings: nil)
        XCTAssertFalse(writer.hasSound)

        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 480, 640, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &made)
        let frame = try XCTUnwrap(made)
        for index in 0..<15 {
            writer.append(frame, look: CameraLook(temperature: 20), at: CMTime(value: CMTimeValue(index), timescale: 30))
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        let isUsable: Bool = await withCheckedContinuation { continuation in
            writer.finish { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(isUsable)

        let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 640, height: 360))
        let result = await saver.finishVideo(recipe.id)
        XCTAssertEqual(result, .saved(assetID: try XCTUnwrap(library.saved.first).id))
    }
}
