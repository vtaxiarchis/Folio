import AppKit
import QuickLookThumbnailing
import FolioCore

/// Loads and caches Finder icons and Quick Look thumbnails.
@MainActor
final class IconProvider {
    static let shared = IconProvider()

    private let iconCache = NSCache<NSString, NSImage>()
    private let thumbnailCache = NSCache<NSString, NSImage>()

    func icon(for item: FileItem, size: CGFloat) -> NSImage {
        let key = "\(item.url.path)|\(Int(size))" as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: item.url.path)
        image.size = NSSize(width: size, height: size)
        iconCache.setObject(image, forKey: key)
        return image
    }

    /// Returns a Quick Look thumbnail for regular files, or `nil` for folders / non-previewable files.
    func thumbnail(for item: FileItem, size: CGFloat) async -> NSImage? {
        guard !item.isDirectory else { return nil }
        let key = "\(item.url.path)|\(Int(size))" as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }

        let scale = NSApp.keyWindow?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: size, height: size),
            scale: scale,
            representationTypes: [.thumbnail, .lowQualityThumbnail]
        )
        do {
            let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            let image = representation.nsImage
            thumbnailCache.setObject(image, forKey: key)
            return image
        } catch {
            return nil
        }
    }
}
