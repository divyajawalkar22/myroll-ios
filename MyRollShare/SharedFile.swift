import Foundation
import UIKit
import UniformTypeIdentifiers

/// A shared photo or video, copied to a temporary folder. The other app's own file is never changed.
struct SharedFile {
    enum Problem: Error { case notMedia, notAvailable }

    let url: URL
    let isVideo: Bool

    static func load(_ provider: NSItemProvider, into folder: URL) async throws -> SharedFile {
        guard let kind = SharedMedia.kind(of: provider.registeredTypeIdentifiers) else { throw Problem.notMedia }
        // A folder each, because two items can have the same name.
        let place = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        do {
            return SharedFile(url: try await copyFile(from: provider, type: kind.type, to: place), isVideo: kind.isVideo)
        } catch {
            // Some apps share a picture that was never a file, such as a fresh screenshot.
            guard !kind.isVideo, let image = await picture(from: provider), let data = image.pngData() else { throw error }
            let url = place.appendingPathComponent("Shared photo.png")
            try data.write(to: url)
            return SharedFile(url: url, isVideo: false)
        }
    }

    /// Copies the file as it is, so its quality, date and place stay the same.
    private static func copyFile(from provider: NSItemProvider, type: String, to place: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { source, error in
                // iOS removes `source` as soon as this block ends.
                guard let source else {
                    continuation.resume(throwing: error ?? Problem.notAvailable)
                    return
                }
                do {
                    let copy = place.appendingPathComponent(source.lastPathComponent)
                    try FileManager.default.copyItem(at: source, to: copy)
                    continuation.resume(returning: copy)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func picture(from provider: NSItemProvider) async -> UIImage? {
        guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            _ = provider.loadObject(ofClass: UIImage.self) { object, _ in continuation.resume(returning: object as? UIImage) }
        }
    }
}
