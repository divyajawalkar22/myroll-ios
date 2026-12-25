import Photos
import UIKit

/// A small copy of a photo for a widget, a notification or an album row.
enum SmallPhoto {
    /// `size` is in pixels. `crops` fills it exactly; otherwise the whole photo fits inside it.
    /// Uses only what is on the iPhone, so a photo that is still in iCloud can be less sharp, or nil.
    static func load(_ asset: PHAsset, size: CGSize, crops: Bool = true) async -> UIImage? {
        let image: UIImage? = await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .exact
            options.isNetworkAccessAllowed = false
            // Asking can wait for the photo database, so it never happens on the main thread.
            DispatchQueue.global(qos: .userInitiated).async {
                PHImageManager.default().requestImage(
                    for: asset, targetSize: size, contentMode: crops ? .aspectFill : .aspectFit, options: options
                ) { image, info in
                    let isPreview = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                    answer.add(image, isLast: !isPreview)
                }
            }
            // A widget has only seconds to draw, so a slow answer isn't waited for.
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { answer.add(nil, isLast: true) }
        }
        guard crops else { return image }
        return image.map { cropped($0, to: size) }
    }

    /// Cuts out the middle. Never enlarges, and keeps panoramas from becoming too large for a widget.
    private static func cropped(_ image: UIImage, to size: CGSize) -> UIImage {
        let width = image.size.width * image.scale, height = image.size.height * image.scale
        guard width > 0, height > 0, size.width > 0, size.height > 0 else { return image }
        let shrink = min(1, width / size.width, height / size.height)
        let target = CGSize(width: max(1, (size.width * shrink).rounded()), height: max(1, (size.height * shrink).rounded()))
        let fill = max(target.width / width, target.height / height)
        let drawn = CGSize(width: width * fill, height: height * fill)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(
                x: (target.width - drawn.width) / 2, y: (target.height - drawn.height) / 2, width: drawn.width, height: drawn.height
            ))
        }
    }

    /// Keeps the best picture so far and answers exactly once.
    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var best: UIImage?
        private var continuation: CheckedContinuation<UIImage?, Never>?

        init(_ continuation: CheckedContinuation<UIImage?, Never>) { self.continuation = continuation }

        func add(_ image: UIImage?, isLast: Bool) {
            lock.lock()
            if let image { best = image }
            let result = best
            let waiting = isLast ? continuation : nil
            if isLast { continuation = nil }
            lock.unlock()
            waiting?.resume(returning: result)
        }
    }
}
