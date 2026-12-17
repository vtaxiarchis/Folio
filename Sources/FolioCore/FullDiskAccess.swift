import Darwin
import Foundation

/// Detects whether the current process has macOS Full Disk Access (FDA).
///
/// macOS protects certain locations (the TCC database, Safari/Mail/Messages data, the user's
/// Trash, and so on) behind Full Disk Access. Opening one of those paths without FDA fails with
/// `EPERM`/`EACCES` and does not show a prompt, while opening it with FDA succeeds — which makes
/// these paths a reliable, prompt-free probe.
public enum FullDiskAccess {
    /// Candidate protected paths, tried in order. The system TCC database is first; the others
    /// are fallbacks in case a future macOS version moves or removes it.
    public static var probePaths: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/Library/Application Support/com.apple.TCC/TCC.db",
            "\(home)/Library/Application Support/com.apple.TCC/TCC.db",
            "\(home)/Library/Safari/Bookmarks.plist",
            "\(home)/Library/Mail",
            "\(home)/Library/Messages/chat.db",
        ]
    }

    /// Returns `true` when the process can read TCC-protected locations (Full Disk Access granted).
    public static func isGranted() -> Bool {
        isGranted(probePaths: probePaths)
    }

    /// Returns `true` if any probe path can be opened for reading.
    ///
    /// - A path that opens means FDA is granted.
    /// - Protected paths (`EPERM` / `EACCES`) and missing paths are skipped so a single absent or
    ///   blocked location doesn't hide a readable one. None of these probes show a user prompt.
    public static func isGranted(probePaths: [String]) -> Bool {
        for path in probePaths {
            let descriptor = open(path, O_RDONLY)
            if descriptor >= 0 {
                close(descriptor)
                return true
            }
        }
        return false
    }
}
