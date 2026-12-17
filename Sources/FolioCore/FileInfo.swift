import Foundation

/// Detailed metadata shown in the Get Info panel.
public struct FileInfo: Sendable, Equatable {
    public let url: URL
    public let name: String
    public let kind: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isSymbolicLink: Bool
    public let isHidden: Bool
    public let size: Int64?
    public let created: Date?
    public let modified: Date?
    public let owner: String?
    public let group: String?
    public let permissions: String?
    public let isReadable: Bool
    public let isWritable: Bool
    public let isExecutable: Bool
    public let symlinkDestination: String?

    public init(
        url: URL,
        name: String,
        kind: String,
        isDirectory: Bool,
        isPackage: Bool,
        isSymbolicLink: Bool,
        isHidden: Bool,
        size: Int64?,
        created: Date?,
        modified: Date?,
        owner: String?,
        group: String?,
        permissions: String?,
        isReadable: Bool,
        isWritable: Bool,
        isExecutable: Bool,
        symlinkDestination: String?
    ) {
        self.url = url
        self.name = name
        self.kind = kind
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isSymbolicLink = isSymbolicLink
        self.isHidden = isHidden
        self.size = size
        self.created = created
        self.modified = modified
        self.owner = owner
        self.group = group
        self.permissions = permissions
        self.isReadable = isReadable
        self.isWritable = isWritable
        self.isExecutable = isExecutable
        self.symlinkDestination = symlinkDestination
    }
}

/// Recursive totals for a folder, calculated off the main thread for Get Info.
public struct FolderSummary: Sendable, Equatable {
    public let totalBytes: Int64
    public let fileCount: Int
    public let folderCount: Int

    public init(totalBytes: Int64, fileCount: Int, folderCount: Int) {
        self.totalBytes = totalBytes
        self.fileCount = fileCount
        self.folderCount = folderCount
    }
}

public extension FileSystemService {
    /// Returns detailed metadata for a single file or folder.
    func info(for url: URL) -> FileInfo? {
        let keys: Set<URLResourceKey> = [
            .nameKey,
            .isDirectoryKey,
            .isPackageKey,
            .isSymbolicLinkKey,
            .isHiddenKey,
            .fileSizeKey,
            .creationDateKey,
            .contentModificationDateKey,
            .isReadableKey,
            .isWritableKey,
            .isExecutableKey,
            .localizedTypeDescriptionKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
        let name = values.name ?? url.lastPathComponent
        let isDirectory = values.isDirectory ?? false
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let mode = (attributes?[.posixPermissions] as? NSNumber)?.intValue
        var symlinkDestination: String?
        if values.isSymbolicLink == true {
            symlinkDestination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
        }

        return FileInfo(
            url: url,
            name: name,
            kind: values.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document"),
            isDirectory: isDirectory,
            isPackage: values.isPackage ?? false,
            isSymbolicLink: values.isSymbolicLink ?? false,
            isHidden: (values.isHidden ?? false) || name.hasPrefix("."),
            size: isDirectory ? nil : Int64(values.fileSize ?? 0),
            created: values.creationDate ?? attributes?[.creationDate] as? Date,
            modified: values.contentModificationDate ?? attributes?[.modificationDate] as? Date,
            owner: attributes?[.ownerAccountName] as? String,
            group: attributes?[.groupOwnerAccountName] as? String,
            permissions: mode.map(Self.permissionDescription),
            isReadable: values.isReadable ?? false,
            isWritable: values.isWritable ?? false,
            isExecutable: values.isExecutable ?? false,
            symlinkDestination: symlinkDestination
        )
    }

    /// Recursively totals the regular files inside `directory` (including package contents).
    func folderSummary(of directory: URL) -> FolderSummary? {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [],
            errorHandler: { _, _ in true }
        ) else { return nil }

        var bytes: Int64 = 0
        var files = 0
        var folders = 0

        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
            if values?.isRegularFile == true {
                bytes += Int64(values?.fileSize ?? 0)
                files += 1
            } else if values?.isDirectory == true {
                folders += 1
            }
        }
        return FolderSummary(totalBytes: bytes, fileCount: files, folderCount: folders)
    }

    /// Formats a POSIX permission mode as `644 (rw-r--r--)`.
    static func permissionDescription(_ mode: Int) -> String {
        func triad(_ shift: Int) -> String {
            let bits = (mode >> shift) & 0o7
            let read = (bits & 4) != 0 ? "r" : "-"
            let write = (bits & 2) != 0 ? "w" : "-"
            let execute = (bits & 1) != 0 ? "x" : "-"
            return read + write + execute
        }
        return String(format: "%03o (%@%@%@)", mode & 0o777, triad(6), triad(3), triad(0))
    }
}
