import Foundation

/// User's choice for a name collision during copy/move.
enum ConflictDecision: Sendable {
    case replace
    case keepBoth
    case skip
}

struct ConflictResolution: Sendable {
    let decision: ConflictDecision
    let applyToAll: Bool
}

struct TransferConflictRequest: Identifiable {
    let id = UUID()
    let sourceURL: URL
    let destinationURL: URL
    let isMove: Bool

    var sourceName: String { sourceURL.lastPathComponent }
    var folderName: String { destinationURL.deletingLastPathComponent().lastPathComponent }
    var folderPath: String { destinationURL.deletingLastPathComponent().path }
}

struct OperationProgressState: Identifiable, Equatable {
    let id: UUID
    var title: String
    var detail: String
    var completedBytes: Int64
    var totalBytes: Int64
    var completedItems: Int
    var totalItems: Int
    var usesBytes: Bool

    var fraction: Double? {
        if usesBytes, totalBytes > 0 {
            return min(1, max(0, Double(completedBytes) / Double(totalBytes)))
        }
        if totalItems > 0 {
            return min(1, max(0, Double(completedItems) / Double(totalItems)))
        }
        return nil
    }
}
