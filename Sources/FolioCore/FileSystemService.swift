import Foundation

public enum FileOperationError: LocalizedError, Equatable {
    case invalidName
    case destinationExists(String)
    case cannotMoveIntoItself

    public var errorDescription: String? {
        switch self {
        case .invalidName:
            return "Names cannot be empty and cannot contain “/” or “:”."
        case .destinationExists(let name):
            return "The name “\(name)” is already taken. Please choose a different name."
        case .cannotMoveIntoItself:
            return "A folder can’t be moved or copied into itself."
        }
    }
}

/// Maps where a moved or copied item came from and where it ended up, for undo support.
public struct TransferRecord: Sendable, Equatable {
    public let source: URL
    public let destination: URL

    public init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
    }
}

/// Records where an item went when moved to the Trash so it can be put back on undo.
public struct TrashRecord: Sendable, Equatable {
    public let original: URL
    public let trashed: URL?

    public init(original: URL, trashed: URL?) {
        self.original = original
        self.trashed = trashed
    }
}

/// Stateless wrapper around the file system. Safe to call from any thread.
public struct FileSystemService: Sendable {
    public init() {}

    private static let resourceKeys: Set<URLResourceKey> = [
        .nameKey,
        .isDirectoryKey,
        .isPackageKey,
        .isHiddenKey,
        .isSymbolicLinkKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .creationDateKey,
        .localizedTypeDescriptionKey,
    ]

    // MARK: - Reading

    public func listContents(of directory: URL, showHidden: Bool = false) throws -> [FileItem] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(Self.resourceKeys),
            options: []
        )
        let items = urls.compactMap { makeItem(at: $0) }
        let visible = showHidden ? items : items.filter { !$0.isHidden }
        return visible.sorted(using: FileSortOrder())
    }

    /// Lists `directory` and merges in entries from `additionalDirectories`, skipping entries
    /// whose names already exist in the primary directory. Used for Applications views that
    /// combine `/Applications` with `/System/Applications`.
    public func listContents(
        of directory: URL,
        merging additionalDirectories: [URL],
        showHidden: Bool = false
    ) throws -> [FileItem] {
        var combined = try listContents(of: directory, showHidden: showHidden)
        for extraDirectory in additionalDirectories {
            guard let extraItems = try? listContents(of: extraDirectory, showHidden: showHidden) else { continue }
            let existingNames = Set(combined.map { $0.name.lowercased() })
            combined.append(contentsOf: extraItems.filter { !existingNames.contains($0.name.lowercased()) })
        }
        return combined.sorted(using: FileSortOrder())
    }

    public func makeItem(at url: URL) -> FileItem? {
        guard let values = try? url.resourceValues(forKeys: Self.resourceKeys) else { return nil }
        let name = values.name ?? url.lastPathComponent
        let isDirectory = values.isDirectory ?? false
        let isPackage = values.isPackage ?? false
        // Normalize so directory URLs from different APIs compare equal as selection IDs.
        let normalizedURL = URL(fileURLWithPath: url.path).standardizedFileURL
        return FileItem(
            url: normalizedURL,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: (values.isHidden ?? false) || name.hasPrefix("."),
            isSymlink: values.isSymbolicLink ?? false,
            size: isDirectory ? nil : Int64(values.fileSize ?? 0),
            modificationDate: values.contentModificationDate,
            creationDate: values.creationDate,
            kind: values.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document")
        )
    }

    /// Recursively searches `directory` for entries whose name contains `query`.
    public func search(
        in directory: URL,
        query: String,
        showHidden: Bool = false,
        limit: Int = 300
    ) -> [SearchHit] {
        search(in: [directory], query: query, showHidden: showHidden, limit: limit)
    }

    /// Recursively searches each directory in `directories` (for example `/Applications` merged
    /// with `/System/Applications`) and returns a combined, de-duplicated result list.
    public func search(
        in directories: [URL],
        query: String,
        showHidden: Bool = false,
        limit: Int = 300
    ) -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        var hits: [SearchHit] = []
        var visitedDirectories = Set<String>()
        var seenItems = Set<String>()

        for directory in directories {
            guard hits.count < limit else { break }
            guard visitedDirectories.insert(directory.standardizedFileURL.path).inserted else { continue }
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(Self.resourceKeys),
                options: [.skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }

            while let url = enumerator.nextObject() as? URL {
                let name = url.lastPathComponent
                let isHiddenName = name.hasPrefix(".") || (try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) == true

                if isHiddenName && !showHidden {
                    let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                    if isDirectory { enumerator.skipDescendants() }
                    continue
                }

                if name.localizedCaseInsensitiveContains(trimmed), let item = makeItem(at: url) {
                    guard seenItems.insert(item.url.path).inserted else { continue }
                    let parent = URL(fileURLWithPath: url.deletingLastPathComponent().path).standardizedFileURL
                    hits.append(SearchHit(item: item, parentURL: parent))
                    if hits.count >= limit { break }
                }
            }
        }

        return hits.sorted { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending }
    }

    // MARK: - Naming helpers

    /// Returns `directory` + `name`, appending " 2", " 3", … when needed to avoid collisions.
    public func uniqueURL(named name: String, in directory: URL) -> URL {
        let (base, ext) = Self.split(name: name, isDirectory: false)
        var candidate = directory.appendingPathComponent(name)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            candidate = directory.appendingPathComponent(next)
            counter += 1
        }
        return candidate
    }

    /// Destination used when moving `url` into a different folder that already has an item with the same name.
    public func uniqueDestination(for url: URL, in directory: URL? = nil) -> URL {
        let targetDirectory = directory ?? url.deletingLastPathComponent()
        let isBrowsableFolder = Self.isBrowsableFolder(url)
        let leafName = isBrowsableFolder
            ? url.lastPathComponent
            : url.deletingPathExtension().lastPathComponent
        let ext = isBrowsableFolder ? "" : url.pathExtension

        var candidate = targetDirectory.appendingPathComponent(url.lastPathComponent)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(leafName) \(counter)" : "\(leafName) \(counter).\(ext)"
            candidate = targetDirectory.appendingPathComponent(next)
            counter += 1
        }
        return candidate
    }

    /// Destination used when duplicating `url` in place: "name copy.ext", "name copy 2.ext", …
    public func uniqueCopyURL(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        let isBrowsableFolder = Self.isBrowsableFolder(url)
        let leafName = isBrowsableFolder
            ? url.lastPathComponent
            : url.deletingPathExtension().lastPathComponent
        let ext = isBrowsableFolder ? "" : url.pathExtension

        func candidate(_ suffix: String) -> URL {
            let name = ext.isEmpty ? "\(leafName) \(suffix)" : "\(leafName) \(suffix).\(ext)"
            return directory.appendingPathComponent(name)
        }

        var result = candidate("copy")
        var counter = 2
        while FileManager.default.fileExists(atPath: result.path) {
            result = candidate("copy \(counter)")
            counter += 1
        }
        return result
    }

    public func uniqueFolderURL(in directory: URL) -> URL {
        let base = "untitled folder"
        var candidate = directory.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    // MARK: - Mutations

    @discardableResult
    public func createFolder(in directory: URL) throws -> URL {
        let url = uniqueFolderURL(in: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    @discardableResult
    public func rename(_ url: URL, to newName: String) throws -> URL {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.contains("\0") else {
            throw FileOperationError.invalidName
        }
        guard name != url.lastPathComponent else { return url }

        let directory = url.deletingLastPathComponent()
        let destination = directory.appendingPathComponent(name)
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: destination.path) {
            let isCaseOnlyRename = destination.path.lowercased() == url.path.lowercased()
            guard isCaseOnlyRename else {
                throw FileOperationError.destinationExists(name)
            }
            // On case-insensitive volumes a direct case-only move can fail; go through a temporary name.
            let temporary = directory.appendingPathComponent(".folio-rename-\(UUID().uuidString)")
            try fileManager.moveItem(at: url, to: temporary)
            do {
                try fileManager.moveItem(at: temporary, to: destination)
            } catch {
                try? fileManager.moveItem(at: temporary, to: url)
                throw error
            }
            return destination
        }

        try fileManager.moveItem(at: url, to: destination)
        return destination
    }

    @discardableResult
    public func duplicate(_ url: URL) throws -> URL {
        let destination = uniqueCopyURL(for: url)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    @discardableResult
    public func moveToTrash(_ urls: [URL]) throws -> [URL] {
        try trashWithRecords(urls).compactMap(\.trashed)
    }

    /// Moves each URL to the Trash and reports the original and resulting Trash URLs.
    public func trashWithRecords(_ urls: [URL]) throws -> [TrashRecord] {
        var records: [TrashRecord] = []
        for url in urls {
            var trashed: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
            records.append(TrashRecord(original: url, trashed: trashed.map { $0 as URL }))
        }
        return records
    }

    /// Moves (or copies) `urls` into `directory`. Name collisions are resolved by appending a counter.
    @discardableResult
    public func transfer(_ urls: [URL], into directory: URL, copy: Bool = false) throws -> [URL] {
        try transferWithRecords(urls, into: directory, copy: copy).map(\.destination)
    }

    /// Same as `transfer`, additionally returning source → destination records so the caller can
    /// undo the move or copy.
    public func transferWithRecords(_ urls: [URL], into directory: URL, copy: Bool = false) throws -> [TransferRecord] {
        let targetDirectory = directory.standardizedFileURL
        let fileManager = FileManager.default
        var records: [TransferRecord] = []

        for url in urls {
            let source = url.standardizedFileURL
            let sourceParent = source.deletingLastPathComponent().standardizedFileURL
            let isSameParent = sourceParent.path == targetDirectory.path

            if !copy && isSameParent { continue }
            if targetDirectory.path == source.path || targetDirectory.path.hasPrefix(source.path + "/") {
                throw FileOperationError.cannotMoveIntoItself
            }

            let destination = fileManager.fileExists(atPath: targetDirectory.appendingPathComponent(source.lastPathComponent).path)
                ? uniqueDestination(for: source, in: targetDirectory)
                : targetDirectory.appendingPathComponent(source.lastPathComponent)

            if copy {
                try fileManager.copyItem(at: source, to: destination)
            } else {
                try fileManager.moveItem(at: source, to: destination)
            }
            records.append(TransferRecord(source: source, destination: destination))
        }
        return records
    }

    // MARK: - Private

    private static func isBrowsableFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
    }

    private static func split(name: String, isDirectory: Bool) -> (base: String, ext: String) {
        guard !isDirectory else { return (name, "") }
        let ns = name as NSString
        let ext = ns.pathExtension
        guard !ext.isEmpty else { return (name, "") }
        return (ns.deletingPathExtension, ext)
    }
}
