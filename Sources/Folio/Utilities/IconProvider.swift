import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import FolioCore

/// Loads and caches Finder icons and Quick Look thumbnails.
@MainActor
final class IconProvider {
    static let shared = IconProvider()

    private let iconCache = NSCache<NSString, NSImage>()
    private let thumbnailCache = NSCache<NSString, NSImage>()

    private let maxConcurrentThumbnails = 4
    private var activeThumbnailCount = 0
    private var waitingThumbnailContinuations: [CheckedContinuation<Void, Never>] = []

    private init() {
        iconCache.countLimit = 600
        thumbnailCache.countLimit = 500
    }

    /// Returns the Finder icon for an item. Generic folders and regular files are cached by
    /// UTType (much cheaper than asking NSWorkspace for every file path); packages and symlinks
    /// (which can carry custom badges/icons) are cached by path.
    func icon(for item: FileItem, size: CGFloat) -> NSImage {
        let pixelSize = Int(size)
        let key: NSString
        let type: UTType?

        if item.isBrowsableFolder {
            key = "type:\(UTType.folder.identifier)|\(pixelSize)" as NSString
            type = .folder
        } else if item.isPackage || item.isSymlink {
            key = "path:\(item.url.path)|\(pixelSize)" as NSString
            type = nil
        } else {
            let ext = item.url.pathExtension
            let resolved = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? .data)
            key = "type:\(resolved.identifier)|\(pixelSize)" as NSString
            type = resolved
        }

        if let cached = iconCache.object(forKey: key) {
            return cached
        }

        let image: NSImage
        if let type {
            image = NSWorkspace.shared.icon(for: type)
        } else {
            image = NSWorkspace.shared.icon(forFile: item.url.path)
        }
        image.size = NSSize(width: size, height: size)
        iconCache.setObject(image, forKey: key)
        return image
    }

    /// Returns a Quick Look thumbnail for regular files, or `nil` for folders / non-previewable
    /// files. Requests are limited to a few concurrent generations and are cancelled when the
    /// requesting SwiftUI cell scrolls away.
    func thumbnail(for item: FileItem, size: CGFloat) async -> NSImage? {
        guard !item.isDirectory, !Task.isCancelled else { return nil }
        let key = "\(item.url.path)|\(Int(size))" as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }

        await acquireThumbnailSlot()
        defer { releaseThumbnailSlot() }

        guard !Task.isCancelled else { return nil }
        if let cached = thumbnailCache.object(forKey: key) { return cached }

        let scale = NSApp.keyWindow?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: size, height: size),
            scale: scale,
            representationTypes: [.thumbnail, .lowQualityThumbnail]
        )

        return await withTaskCancellationHandler(operation: {
            do {
                let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                guard !Task.isCancelled else { return nil }
                let image = representation.nsImage
                thumbnailCache.setObject(image, forKey: key)
                return image
            } catch {
                return nil
            }
        }, onCancel: {
            QLThumbnailGenerator.shared.cancel(request)
        })
    }

    private func acquireThumbnailSlot() async {
        if activeThumbnailCount < maxConcurrentThumbnails {
            activeThumbnailCount += 1
            return
        }
        await withCheckedContinuation { continuation in
            waitingThumbnailContinuations.append(continuation)
        }
    }

    private func releaseThumbnailSlot() {
        if waitingThumbnailContinuations.isEmpty {
            activeThumbnailCount = max(0, activeThumbnailCount - 1)
        } else {
            let next = waitingThumbnailContinuations.removeFirst()
            next.resume()
        }
    }
}
