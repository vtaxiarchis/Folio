import Foundation

/// Disk space summary for the volume containing the current folder, shown in the status bar.
struct VolumeSpaceInfo: Equatable {
    let name: String
    let totalBytes: Int64
    let availableBytes: Int64
    let isInternal: Bool

    var freeFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(availableBytes) / Double(totalBytes)))
    }

    var freeText: String {
        "\(Self.formatted(availableBytes)) free"
    }

    var helpText: String {
        let percent = Int((freeFraction * 100).rounded())
        return "\(name): \(Self.formatted(availableBytes)) free of \(Self.formatted(totalBytes)) (\(percent)% free)"
    }

    private static func formatted(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
