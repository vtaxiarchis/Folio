import Darwin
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
        var isDirectory = values.isDirectory ?? false
        var isPackage = values.isPackage ?? false
        let isSymlink = values.isSymbolicLink ?? false
        // Treat symlinks/aliases to folders (e.g. Desktop and Documents inside iCloud Drive) as
        // browsable folders, matching Finder; symlinks to files stay non-browsable items.
        if isSymlink && !isDirectory,
           let targetValues = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) {
            isDirectory = targetValues.isDirectory ?? false
            isPackage = targetValues.isPackage ?? false
        }
        // Normalize so directory URLs from different APIs compare equal as selection IDs.
        let normalizedURL = URL(fileURLWithPath: url.path).standardizedFileURL
        var isHidden = (values.isHidden ?? false) || name.hasPrefix(".")
        // Finder shows Desktop and Documents inside iCloud Drive as folders even though macOS
        // flags those symlinks as hidden; keep them visible and undimmed there.
        if isSymlink && isHidden && (name == "Desktop" || name == "Documents") {
            let parentPath = url.deletingLastPathComponent().standardizedFileURL.path
            let iCloudRoot = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Mobile Documents", isDirectory: true)
                .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
                .standardizedFileURL.path
            if parentPath == iCloudRoot {
                isHidden = false
            }
        }
        return FileItem(
            url: normalizedURL,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: isHidden,
            isSymlink: isSymlink,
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
        limit: Int = 300,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) -> [SearchHit] {
        search(
            in: [directory],
            query: query,
            showHidden: showHidden,
            limit: limit,
            shouldCancel: shouldCancel
        )
    }

    /// Recursively searches each directory in `directories` (for example `/Applications` merged
    /// with `/System/Applications`) and returns a combined, de-duplicated result list.
    ///
    /// Searching the boot volume root (`/`, shown as “Macintosh HD”) prioritizes user folders
    /// and application directories instead of walking the entire system/Library tree and the
    /// `/System/Volumes/Data` firmlink, which made root searches take tens of seconds and fill
    /// the result limit with system files before reaching the user’s files.
    public func search(
        in directories: [URL],
        query: String,
        showHidden: Bool = false,
        limit: Int = 300,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        var hits: [SearchHit] = []
        var visitedDirectories = Set<String>()
        var seenItems = Set<String>()

        func sortedHits() -> [SearchHit] {
            hits.sorted { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending }
        }

        // Expand the boot-volume root into user-facing roots and check the visible root children
        // (Applications, Library, System, Users) directly for name matches.
        var searchDirectories: [URL] = []
        for directory in directories {
            let normalized = directory.standardizedFileURL
            if normalized.path == "/" {
                if let rootChildren = try? FileManager.default.contentsOfDirectory(
                    at: normalized,
                    includingPropertiesForKeys: Array(Self.resourceKeys),
                    options: []
                ) {
                    rootLoop: for child in rootChildren {
                        let name = child.lastPathComponent
                        if name.hasPrefix(".") { continue }
                        if let values = try? child.resourceValues(forKeys: [.isHiddenKey]), values.isHidden == true {
                            continue
                        }
                        if name.localizedCaseInsensitiveContains(trimmed), let item = makeItem(at: child) {
                            if seenItems.insert(item.url.path).inserted {
                                hits.append(SearchHit(item: item, parentURL: normalized))
                                if hits.count >= limit { break rootLoop }
                            }
                        }
                    }
                }
                for path in ["/Users", "/Applications", "/System/Applications"] {
                    let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
                    var isDirectory: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                       isDirectory.boolValue,
                       !searchDirectories.contains(url) {
                        searchDirectories.append(url)
                    }
                }
            } else if !searchDirectories.contains(normalized) {
                searchDirectories.append(normalized)
            }
        }

        for directory in searchDirectories {
            guard hits.count < limit else { break }
            guard visitedDirectories.insert(directory.path).inserted else { continue }
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(Self.resourceKeys),
                options: [.skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }

            while let url = enumerator.nextObject() as? URL {
                if shouldCancel?() == true { return [] }
                // Never walk the Data volume mirror underneath /System; it duplicates the whole
                // user filesystem and can loop/drag out root searches.
                if url.path.hasPrefix("/System/Volumes/") {
                    enumerator.skipDescendants()
                    continue
                }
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

        return sortedHits()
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

    // MARK: - Progress-aware copy / move

    /// Total size in bytes of the regular files inside `url` (recursively for folders).
    public func totalBytes(of url: URL, shouldCancel: (@Sendable () -> Bool)? = nil) -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        if !isDirectory.boolValue {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Int64(size)
        }
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }
        for case let fileURL as URL in enumerator {
            if shouldCancel?() == true { break }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    /// Whether two paths live on the same device/volume.
    public func sameVolume(_ first: URL, _ second: URL) -> Bool {
        guard let firstDevice = deviceID(of: first), let secondDevice = deviceID(of: second) else {
            return false
        }
        return firstDevice == secondDevice
    }

    private func deviceID(of url: URL) -> dev_t? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        return info.st_dev
    }

    /// Copies a file or folder recursively (preserving metadata, xattrs, ACLs and symlinks) and
    /// reports cumulative bytes copied plus the current file name. If `shouldCancel` becomes
    /// true the copy stops, the partial destination is removed, and `CancellationError` is thrown.
    public func copyItemWithProgress(
        from source: URL,
        to destination: URL,
        shouldCancel: (@Sendable () -> Bool)? = nil,
        progress: (@Sendable (Int64, String?) -> Void)? = nil
    ) throws {
        let context = CopyProgressContext(handler: progress, shouldCancel: shouldCancel)
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }

        copyfile_state_set(
            state,
            UInt32(COPYFILE_STATE_STATUS_CB),
            unsafeBitCast(copyFileStatusCallback, to: UnsafeRawPointer.self)
        )
        let result: Int32 = withExtendedLifetime(context) {
            copyfile_state_set(
                state,
                UInt32(COPYFILE_STATE_STATUS_CTX),
                Unmanaged.passUnretained(context).toOpaque()
            )
            return copyfile(
                source.path,
                destination.path,
                state,
                UInt32(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW)
            )
        }
        if result != 0 {
            if shouldCancel?() == true {
                // Never leave a half-copied item behind when the user cancels.
                try? FileManager.default.removeItem(at: destination)
                throw CancellationError()
            }
            let code = errno
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(code),
                userInfo: [NSFilePathErrorKey: source.path]
            )
        }
    }

    /// Moves an item. Same-volume moves are atomic; cross-volume moves copy with progress and
    /// then remove the source (rolling the copy back if the source can't be removed).
    public func moveItemWithProgress(
        from source: URL,
        to destination: URL,
        shouldCancel: (@Sendable () -> Bool)? = nil,
        progress: (@Sendable (Int64, String?) -> Void)? = nil
    ) throws {
        let fileManager = FileManager.default
        let sourceParent = source.deletingLastPathComponent().standardizedFileURL
        let destinationParent = destination.deletingLastPathComponent().standardizedFileURL
        if sameVolume(sourceParent, destinationParent) {
            try fileManager.moveItem(at: source, to: destination)
            return
        }
        try copyItemWithProgress(from: source, to: destination, shouldCancel: shouldCancel, progress: progress)
        do {
            try fileManager.removeItem(at: source)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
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

private final class CopyProgressContext: @unchecked Sendable {
    let handler: (@Sendable (Int64, String?) -> Void)?
    let shouldCancel: (@Sendable () -> Bool)?
    var completedBytes: Int64 = 0
    private var lastReportTime = Date.distantPast

    init(
        handler: (@Sendable (Int64, String?) -> Void)?,
        shouldCancel: (@Sendable () -> Bool)?
    ) {
        self.handler = handler
        self.shouldCancel = shouldCancel
    }

    func emit(_ bytes: Int64, fileName: String?, force: Bool) {
        guard let handler else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastReportTime) >= 0.08 else { return }
        lastReportTime = now
        handler(bytes, fileName)
    }
}

private let copyFileStatusCallback: @convention(c) (
    Int32,
    Int32,
    OpaquePointer?,
    UnsafePointer<CChar>?,
    UnsafePointer<CChar>?,
    UnsafeMutableRawPointer?
) -> Int32 = { what, stage, state, src, _, ctx in
    guard let ctx, let state else { return COPYFILE_CONTINUE }
    let context = Unmanaged<CopyProgressContext>.fromOpaque(ctx).takeUnretainedValue()
    if context.shouldCancel?() == true { return COPYFILE_QUIT }
    let fileName = src.map { URL(fileURLWithPath: String(cString: $0)).lastPathComponent }

    if what == COPYFILE_RECURSE_FILE {
        if stage == COPYFILE_FINISH {
            var copied: off_t = 0
            if copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied) == 0 {
                context.completedBytes += Int64(copied)
            }
            context.emit(context.completedBytes, fileName: fileName, force: true)
        }
    } else if what == COPYFILE_COPY_DATA && stage == COPYFILE_PROGRESS {
        var copied: off_t = 0
        if copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied) == 0 {
            context.emit(context.completedBytes + Int64(copied), fileName: fileName, force: false)
        }
    }
    return COPYFILE_CONTINUE
}
