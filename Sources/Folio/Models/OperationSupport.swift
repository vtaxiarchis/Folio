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

/// Thread-safe cancellation flag shared between the main-actor operation driver and the
/// background copy/scan jobs it awaits.
final class OperationCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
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
    var isCancelling: Bool = false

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
