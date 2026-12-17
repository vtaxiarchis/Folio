import Foundation
import FolioCore

enum FileFormat {
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static func size(_ item: FileItem) -> String {
        guard let size = item.size else { return "--" }
        return byteFormatter.string(fromByteCount: size)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "--" }
        return dateFormatter.string(from: date)
    }
}
