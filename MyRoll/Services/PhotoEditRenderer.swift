import CoreImage
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Draws an edit. The preview and the saved file both come from here, so they look the same.
/// Order: colour, highlights and shadows, sharpness, rotation and crop, vignette, drawings.
/// Slow, so never call it on the main thread. Android equivalent: `PhotoEditRenderer.kt`.
enum PhotoEditRenderer {
    /// Works on the photo's own numbers, like Android, instead of converting colours first.
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    private static let converter = CIContext()

    /// An upright photo whose first pixel is at zero.
    struct Source: @unchecked Sendable {
        let image: CIImage
        let colorSpace: CGColorSpace
        var size: CGSize { image.extent.size }

        init?(_ image: CIImage) {
            guard !image.extent.isInfinite, !image.extent.isEmpty else { return nil }
            var image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
            if let space = image.colorSpace, space.model == .rgb, !PhotoEditRenderer.isUnusual(space) {
                colorSpace = space
            } else {
                // Gray, print and HDR photos become ordinary colour photos first.
                let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                guard let converted = PhotoEditRenderer.converter.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space) else { return nil }
                image = CIImage(cgImage: converted)
                colorSpace = space
            }
            self.image = image
        }
    }

    private static func isUnusual(_ space: CGColorSpace) -> Bool {
        let name = (space.name as String?) ?? ""
        return CGColorSpaceUsesExtendedRange(space) || ["HLG", "PQ", "Linear"].contains { name.contains($0) }
    }

    // MARK: Opening

    /// A smaller copy for the preview.
    static func open(_ url: URL, longestSide: Int) -> Source? {
        guard let file = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(file, 0, options as CFDictionary).flatMap { Source(CIImage(cgImage: $0)) }
    }

    /// The photo at full size.
    static func open(_ url: URL) -> Source? {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
        // RAW files get the same picture as the preview, not Core Image's own reading of the sensor.
        if type?.conforms(to: .rawImage) == true { return open(url, longestSide: 8064) }
        return CIImage(contentsOf: url, options: [.applyOrientationProperty: true]).flatMap(Source.init) ?? open(url, longestSide: 8064)
    }

    // MARK: Drawing

    static func render(_ source: Source, _ edit: PhotoEdit, includesCrop: Bool = true) -> CGImage? {
        let image = apply(edit, to: source, includesCrop: includesCrop)
        return context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: source.colorSpace)
    }

    static func apply(_ edit: PhotoEdit, to source: Source, includesCrop: Bool = true) -> CIImage {
        var image = develop(source.image, edit)
        let frame = EditFrame(source: source.size, edit: edit, includesCrop: includesCrop)
        let bounds = CGRect(origin: .zero, size: frame.size)
        if !frame.transform.isIdentity || frame.size != source.size {
            // Core Image measures from the bottom left, and the frame from the top left.
            let transform = flip(source.size.height).concatenating(frame.transform).concatenating(flip(frame.size.height))
            // Stretching the edge pixels outward keeps the new edges sharp.
            image = image.clampedToExtent().transformed(by: transform).cropped(to: bounds)
        }
        if edit[.vignette] != 0, let shade = shading(of: frame.size, amount: edit[.vignette]) {
            image = shade.composited(over: image).cropped(to: bounds)
        }
        if !edit.strokes.isEmpty, let lines = drawing(edit.strokes, source: source, frame: frame) {
            image = lines.composited(over: image).cropped(to: bounds)
        }
        return image
    }

    private static func flip(_ height: CGFloat) -> CGAffineTransform { CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height) }

    private static func develop(_ source: CIImage, _ edit: PhotoEdit) -> CIImage {
        var image = source
        let matrix = edit.colorMatrix
        if matrix != .identity {
            func vector(_ row: [Double]) -> CIVector { CIVector(x: row[0], y: row[1], z: row[2], w: 0) }
            image = clamp(image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": vector(matrix.rows[0]), "inputGVector": vector(matrix.rows[1]), "inputBVector": vector(matrix.rows[2]),
                "inputBiasVector": CIVector(x: matrix.rows[0][3] / 255, y: matrix.rows[1][3] / 255, z: matrix.rows[2][3] / 255, w: 0),
            ]))
        }
        if edit.shadows != 0 || edit[.highlights] != 0 {
            image = image.applyingFilter("CIColorCube", parameters: [
                "inputCubeDimension": toneSteps,
                "inputCubeData": toneCube(shadows: edit.shadows, highlights: edit[.highlights]),
            ])
        }
        if let weights = edit.sharpenWeights {
            image = clamp(image.clampedToExtent().applyingFilter("CIConvolution3X3", parameters: [
                "inputWeights": CIVector(values: weights.map { CGFloat($0) }, count: 9), "inputBias": 0,
            ]).cropped(to: source.extent))
        }
        return image
    }

    private static func clamp(_ image: CIImage) -> CIImage {
        image.applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0), "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
        ])
    }

    private static let toneSteps = 32

    /// The new colour of evenly spaced colours. Core Image fills in the ones between.
    private static func toneCube(shadows: Double, highlights: Double) -> Data {
        let last = Double(toneSteps - 1)
        var values: [Float] = []
        values.reserveCapacity(toneSteps * toneSteps * toneSteps * 4)
        for blue in 0..<toneSteps {
            for green in 0..<toneSteps {
                for red in 0..<toneSteps {
                    let r = Double(red) / last, g = Double(green) / last, b = Double(blue) / last
                    let brightness = (77 * r + 150 * g + 29 * b) / 256
                    let shift = PhotoEdit.toneShift(brightness, shadows: shadows, highlights: highlights)
                    values.append(Float(min(max(r + shift, 0), 1)))
                    values.append(Float(min(max(g + shift, 0), 1)))
                    values.append(Float(min(max(b + shift, 0), 1)))
                    values.append(1)
                }
            }
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Darkens the edges when positive and lightens them when negative.
    private static func shading(of size: CGSize, amount: Double) -> CIImage? {
        // The shading is soft, so a small copy looks the same and saves memory.
        let scale = min(1, 1024 / max(size.width, size.height))
        let width = max(Int(size.width * scale), 1), height = max(Int(size.height * scale), 1)
        let opacity = CGFloat(amount > 0 ? amount * 0.85 : -amount * 0.6)
        let level: CGFloat = amount > 0 ? 0 : 1
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = makeCanvas(width, height, space),
              let gradient = CGGradient(
                colorsSpace: space,
                colors: [0, 0, opacity * 0.45, opacity].map { CGColor(srgbRed: level, green: level, blue: level, alpha: $0) } as CFArray,
                locations: [0, 0.42, 0.75, 1]
              ) else { return nil }
        let center = CGPoint(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        canvas.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                  endRadius: hypot(CGFloat(width), CGFloat(height)) / 2, options: .drawsAfterEndLocation)
        return canvas.makeImage().map { stretch($0, to: size) }
    }

    private static func drawing(_ strokes: [MarkupStroke], source: Source, frame: EditFrame) -> CIImage? {
        // Lines on very large photos are drawn at 16 megapixels, to save memory.
        let scale = min(1, sqrt(16_000_000 / (frame.size.width * frame.size.height)))
        let width = max(Int(frame.size.width * scale), 1), height = max(Int(frame.size.height * scale), 1)
        guard let canvas = makeCanvas(width, height, source.colorSpace) else { return nil }
        canvas.concatenate(flip(CGFloat(height)))
        canvas.setLineCap(.round)
        canvas.setLineJoin(.round)
        let transform = CGAffineTransform(scaleX: source.size.width, y: source.size.height)
            .concatenating(frame.transform)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        for stroke in strokes {
            guard let first = stroke.points.first?.applying(transform) else { continue }
            canvas.beginPath()
            canvas.move(to: first)
            // A tap is a dot.
            if stroke.points.count == 1 { canvas.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
            for point in stroke.points.dropFirst() { canvas.addLine(to: point.applying(transform)) }
            canvas.setLineWidth(max(CGFloat(stroke.width) * min(source.size.width, source.size.height) * frame.scale * scale, 1))
            canvas.setStrokeColor(CGColor(
                srgbRed: CGFloat((stroke.color >> 16) & 0xFF) / 255, green: CGFloat((stroke.color >> 8) & 0xFF) / 255,
                blue: CGFloat(stroke.color & 0xFF) / 255, alpha: stroke.isHighlighter ? MarkupStroke.highlighterOpacity : 1
            ))
            canvas.strokePath()
        }
        return canvas.makeImage().map { stretch($0, to: frame.size) }
    }

    private static func makeCanvas(_ width: Int, _ height: Int, _ space: CGColorSpace) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func stretch(_ image: CGImage, to size: CGSize) -> CIImage {
        CIImage(cgImage: image).clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(image.width), y: size.height / CGFloat(image.height)))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    // MARK: Enhance and filter pictures

    static func enhancement(for source: Source) -> AutoEnhance? {
        guard let picture = small(source, longestSide: 256) else { return nil }
        let width = picture.width, height = picture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: source.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var histogram = [Int](repeating: 0, count: 256)
        for level in PhotoCheck.Gray(rgba: bytes, width: width, height: height).pixels { histogram[min(level, 255)] += 1 }
        return AutoEnhance(histogram: histogram)
    }

    /// The photo in every filter, small.
    static func filterPictures(for source: Source) -> [PhotoFilter: CGImage] {
        guard let picture = small(source, longestSide: 240), let thumbnail = Source(CIImage(cgImage: picture)) else { return [:] }
        var pictures: [PhotoFilter: CGImage] = [:]
        for filter in PhotoFilter.allCases {
            var edit = PhotoEdit()
            edit.filter = filter
            pictures[filter] = render(thumbnail, edit)
        }
        return pictures
    }

    private static func small(_ source: Source, longestSide: CGFloat) -> CGImage? {
        let scale = min(1, longestSide / max(source.size.width, source.size.height))
        let image = source.image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let bounds = CGRect(x: 0, y: 0, width: max(1, (source.size.width * scale).rounded(.down)), height: max(1, (source.size.height * scale).rounded(.down)))
        return context.createCGImage(image, from: bounds, format: .RGBA8, colorSpace: source.colorSpace)
    }

    // MARK: Writing a file

    /// Writes the edited photo at full size, with the original's date, place and camera details.
    /// The file is checked before anyone may use it.
    static func write(_ edit: PhotoEdit, of original: URL, to file: URL, type: UTType) throws {
        guard let source = open(original), let image = render(source, edit) else { throw EditError.photoFailed }
        try write(image, detailsOf: original, to: file, type: type)
    }

    /// Writes an upright picture with the date, place and camera details of another photo file, then checks it.
    static func write(_ image: CGImage, detailsOf original: URL, to file: URL, type: UTType) throws {
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil) else { throw EditError.photoFailed }
        var details: [CFString: Any] = [:]
        if let reader = CGImageSourceCreateWithURL(original as CFURL, nil) {
            details = CGImageSourceCopyPropertiesAtIndex(reader, 0, nil) as? [CFString: Any] ?? [:]
        }
        // The new picture is already upright, and Apple's private notes describe the old one.
        details[kCGImagePropertyOrientation] = 1
        if var tiff = details[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            details[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = details[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = nil
            exif[kCGImagePropertyExifPixelYDimension] = nil
            details[kCGImagePropertyExifDictionary] = exif
        }
        details[kCGImagePropertyMakerAppleDictionary] = nil
        details[kCGImageDestinationLossyCompressionQuality] = 0.95
        CGImageDestinationAddImage(destination, image, details as CFDictionary)
        guard CGImageDestinationFinalize(destination),
              let check = CGImageSourceCreateWithURL(file as CFURL, nil),
              let written = CGImageSourceCopyPropertiesAtIndex(check, 0, nil) as? [CFString: Any],
              written[kCGImagePropertyPixelWidth] as? Int == image.width,
              written[kCGImagePropertyPixelHeight] as? Int == image.height else { throw EditError.photoFailed }
    }
}

enum EditError: LocalizedError {
    case cannotOpen, photoFailed, videoFailed

    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "This item can't be opened for editing. It may still be in iCloud, or in a format iOS can't read."
        case .photoFailed: return "The photo couldn't be edited. The original is unchanged."
        case .videoFailed: return "The video couldn't be edited. The original is unchanged."
        }
    }
}
