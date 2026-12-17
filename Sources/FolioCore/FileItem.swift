import Foundation

/// A single entry in the file system, with the metadata Folio needs to display and sort it.
public struct FileItem: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    public let size: Int64?
    public let modificationDate: Date?
    public let creationDate: Date?
    public let kind: String

    public var id: URL { url }

    /// Folders that can be browsed inline. Packages (`.app`, `.photoslibrary`, …) are treated as single files.
    public var isBrowsableFolder: Bool { isDirectory && !isPackage }

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isPackage: Bool = false,
        isHidden: Bool = false,
        isSymlink: Bool = false,
        size: Int64? = nil,
        modificationDate: Date? = nil,
        creationDate: Date? = nil,
        kind: String? = nil
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.isSymlink = isSymlink
        self.size = size
        self.modificationDate = modificationDate
        self.creationDate = creationDate
        self.kind = kind ?? (isDirectory ? "Folder" : "Document")
    }
}

/// A file system search result, remembering which folder it was found in.
public struct SearchHit: Identifiable, Hashable, Sendable {
    public let item: FileItem
    public let parentURL: URL

    public var id: URL { item.url }

    public init(item: FileItem, parentURL: URL) {
        self.item = item
        self.parentURL = parentURL
    }
}

public enum SortField: String, CaseIterable, Hashable, Sendable {
    case name
    case dateModified
    case size
    case kind

    public var title: String {
        switch self {
        case .name: return "Name"
        case .dateModified: return "Date Modified"
        case .size: return "Size"
        case .kind: return "Kind"
        }
    }

    public var defaultAscending: Bool {
        switch self {
        case .name, .kind: return true
        case .dateModified, .size: return false
        }
    }
}

public struct FileSortOrder: Equatable, Sendable {
    public var field: SortField
    public var ascending: Bool
    public var foldersOnTop: Bool

    public init(field: SortField = .name, ascending: Bool = true, foldersOnTop: Bool = true) {
        self.field = field
        self.ascending = ascending
        self.foldersOnTop = foldersOnTop
    }
}

public extension Sequence where Element == FileItem {
    func sorted(using order: FileSortOrder) -> [FileItem] {
        sorted { lhs, rhs in
            if order.foldersOnTop {
                let lhsFolder = lhs.isBrowsableFolder
                let rhsFolder = rhs.isBrowsableFolder
                if lhsFolder != rhsFolder { return lhsFolder }
            }

            var result: ComparisonResult
            switch order.field {
            case .name:
                result = lhs.name.localizedStandardCompare(rhs.name)
            case .kind:
                result = lhs.kind.localizedStandardCompare(rhs.kind)
            case .dateModified:
                let lhsDate = lhs.modificationDate ?? .distantPast
                let rhsDate = rhs.modificationDate ?? .distantPast
                result = lhsDate == rhsDate ? .orderedSame : (lhsDate < rhsDate ? .orderedAscending : .orderedDescending)
            case .size:
                let lhsSize = lhs.size ?? -1
                let rhsSize = rhs.size ?? -1
                result = lhsSize == rhsSize ? .orderedSame : (lhsSize < rhsSize ? .orderedAscending : .orderedDescending)
            }

            if result == .orderedSame {
                result = lhs.name.localizedStandardCompare(rhs.name)
            }
            return order.ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }
}
