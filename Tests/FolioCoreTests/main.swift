import Darwin
import Foundation
import FolioCore

// Plain executable test runner: the Command Line Tools toolchain doesn't ship the XCTest or
// Swift Testing macro plugins, so file-system checks run with `swift run FolioCoreTests`.

private var passed = 0
private var failed = 0

private func check(_ condition: Bool, _ message: String, line: UInt = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("    ✗ \(message) (line \(line))")
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", line: UInt = #line) {
    check(actual == expected, "\(message) expected \(expected), got \(actual)", line: line)
}

private func expectThrows<E: Error & Equatable>(_ expected: E, _ message: String = "", line: UInt = #line, _ body: () throws -> Void) {
    do {
        try body()
        check(false, "\(message) expected \(expected), but nothing was thrown", line: line)
    } catch let error as E {
        check(error == expected, "\(message) expected \(expected), got \(error)", line: line)
    } catch {
        check(false, "\(message) expected \(expected), got \(error)", line: line)
    }
}

private final class ProgressRecorder: @unchecked Sendable {
    var values: [Int64] = []
    var names: [String?] = []
}

private final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class Fixture {
    let root: URL
    let service = FileSystemService()

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioChecks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ name: String, in directory: URL? = nil, contents: String = "hello") throws -> URL {
        let url = (directory ?? root).appendingPathComponent(name)
        try contents.data(using: .utf8)!.write(to: url)
        return url
    }

    func mkdir(_ name: String, in directory: URL? = nil) throws -> URL {
        let url = (directory ?? root).appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
}

private func run(_ name: String, _ body: (Fixture) throws -> Void) {
    let before = failed
    do {
        let fixture = try Fixture()
        try body(fixture)
    } catch {
        failed += 1
        print("    ✗ threw unexpected error: \(error)")
    }
    let status = failed == before ? "PASS" : "FAIL"
    print("[\(status)] \(name)")
}

// MARK: - Checks

run("listContents keeps folders on top and sorts naturally") { f in
    _ = try f.write("file10.txt")
    _ = try f.write("file2.txt")
    _ = try f.write(".secret")
    _ = try f.mkdir("Zeta")
    _ = try f.mkdir("alpha")

    let items = try f.service.listContents(of: f.root)

    expectEqual(items.map(\.name), ["alpha", "Zeta", "file2.txt", "file10.txt"])
    check(items[0].isBrowsableFolder, "folder first")
    check(!items[2].isBrowsableFolder, "file later")
    expectEqual(items[2].size, 5)
    expectEqual(items[0].size, nil)
    check(!items.contains { $0.name == ".secret" }, "hidden file excluded")
}

run("listContents shows hidden files on request") { f in
    _ = try f.write(".secret")
    _ = try f.write("visible.txt")

    let items = try f.service.listContents(of: f.root, showHidden: true)

    expectEqual(Set(items.map(\.name)), [".secret", "visible.txt"])
    check(items.first { $0.name == ".secret" }?.isHidden == true, "hidden flag set")
}

run("sorting by size descending") { f in
    _ = try f.write("small.txt", contents: "a")
    _ = try f.write("large.txt", contents: String(repeating: "a", count: 100))
    _ = try f.write("medium.txt", contents: String(repeating: "a", count: 10))

    let sorted = try f.service.listContents(of: f.root).sorted(using: FileSortOrder(field: .size, ascending: false))

    expectEqual(sorted.map(\.name), ["large.txt", "medium.txt", "small.txt"])
}

run("sorting by date modified") { f in
    let old = try f.write("old.txt")
    let new = try f.write("new.txt")
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: old.path)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2_000)], ofItemAtPath: new.path)

    let newestFirst = try f.service.listContents(of: f.root).sorted(using: FileSortOrder(field: .dateModified, ascending: false))

    expectEqual(newestFirst.map(\.name), ["new.txt", "old.txt"])
}

run("recursive search finds nested matches and skips hidden folders") { f in
    let nested = try f.mkdir("Nested")
    _ = try f.write("Report-2026.pdf")
    _ = try f.write("other.txt", in: nested)
    _ = try f.write("nested-report.txt", in: nested)
    let hiddenDir = try f.mkdir(".hidden")
    _ = try f.write("report-hidden.txt", in: hiddenDir)

    let hits = f.service.search(in: f.root, query: "report")

    expectEqual(Set(hits.map(\.item.name)), ["Report-2026.pdf", "nested-report.txt"])
    let nestedHit = hits.first { $0.item.name == "nested-report.txt" }
    expectEqual(nestedHit?.parentURL.path, nested.standardizedFileURL.path)
    check(f.service.search(in: f.root, query: "   ").isEmpty, "blank query returns nothing")
}

run("merged listing combines folders and keeps the primary entry on name collisions") { f in
    let primary = try f.mkdir("Applications")
    let system = try f.mkdir("SystemApplications")
    _ = try f.write("Shared.app", in: primary, contents: "primary")
    _ = try f.write("Notes.app", in: primary)
    _ = try f.write("Shared.app", in: system, contents: "system")
    _ = try f.write("Mail.app", in: system)

    let merged = try f.service.listContents(of: primary, merging: [system, f.root.appendingPathComponent("Missing")])
    expectEqual(Set(merged.map(\.name)), ["Shared.app", "Notes.app", "Mail.app"])
    let shared = merged.first { $0.name == "Shared.app" }
    expectEqual(shared?.url.standardizedFileURL.path, primary.appendingPathComponent("Shared.app").standardizedFileURL.path)
}

run("search across multiple directories merges results and ignores repeated directories") { f in
    let first = try f.mkdir("Apps")
    let second = try f.mkdir("SystemApps")
    _ = try f.write("Notes.app", in: first)
    _ = try f.write("Mail.app", in: second)

    let hits = f.service.search(in: [first, second, first], query: "app")
    expectEqual(Set(hits.map(\.item.name)), ["Notes.app", "Mail.app"])
    let notes = hits.filter { $0.item.name == "Notes.app" }
    expectEqual(notes.count, 1, "the repeated directory is only searched once")
    expectEqual(notes.first?.parentURL.path, first.standardizedFileURL.path)
}

run("rename moves the file and trims whitespace") { f in
    let file = try f.write("draft.txt")

    let renamed = try f.service.rename(file, to: "  final.txt ")

    expectEqual(renamed.lastPathComponent, "final.txt")
    check(!FileManager.default.fileExists(atPath: file.path), "old path gone")
    check(FileManager.default.fileExists(atPath: renamed.path), "new path exists")
}

run("rename rejects invalid names and collisions") { f in
    _ = try f.write("one.txt")
    let two = try f.write("two.txt")

    expectThrows(FileOperationError.invalidName) { _ = try f.service.rename(two, to: "   ") }
    expectThrows(FileOperationError.invalidName) { _ = try f.service.rename(two, to: "bad/name") }
    expectThrows(FileOperationError.destinationExists("one.txt")) { _ = try f.service.rename(two, to: "one.txt") }
    check(FileManager.default.fileExists(atPath: two.path), "original survives failed rename")
}

run("rename supports case-only changes") { f in
    let file = try f.write("notes.txt")

    let renamed = try f.service.rename(file, to: "Notes.txt")

    expectEqual(renamed.lastPathComponent, "Notes.txt")
    let names = try FileManager.default.contentsOfDirectory(atPath: f.root.path)
    expectEqual(names, ["Notes.txt"])
}

run("createFolder generates unique untitled names") { f in
    let first = try f.service.createFolder(in: f.root)
    let second = try f.service.createFolder(in: f.root)

    expectEqual(first.lastPathComponent, "untitled folder")
    expectEqual(second.lastPathComponent, "untitled folder 2")
    var isDirectory: ObjCBool = false
    check(FileManager.default.fileExists(atPath: second.path, isDirectory: &isDirectory) && isDirectory.boolValue, "second folder exists")
}

run("duplicate creates numbered copies of files and folders") { f in
    let file = try f.write("photo.jpg", contents: "data")

    let copy1 = try f.service.duplicate(file)
    let copy2 = try f.service.duplicate(file)

    expectEqual(copy1.lastPathComponent, "photo copy.jpg")
    expectEqual(copy2.lastPathComponent, "photo copy 2.jpg")
    expectEqual(try String(contentsOf: copy1, encoding: .utf8), "data")

    let folder = try f.mkdir("Project")
    _ = try f.write("main.swift", in: folder)
    let folderCopy = try f.service.duplicate(folder)
    expectEqual(folderCopy.lastPathComponent, "Project copy")
    check(FileManager.default.fileExists(atPath: folderCopy.appendingPathComponent("main.swift").path), "folder contents copied")
}

run("transfer resolves name collisions and preserves existing files") { f in
    let destination = try f.mkdir("Destination")
    _ = try f.write("same.txt", in: destination, contents: "existing")
    let source = try f.write("same.txt", contents: "incoming")

    let moved = try f.service.transfer([source], into: destination)

    expectEqual(moved.map(\.lastPathComponent), ["same 2.txt"])
    expectEqual(try String(contentsOf: moved[0], encoding: .utf8), "incoming")
    expectEqual(try String(contentsOf: destination.appendingPathComponent("same.txt"), encoding: .utf8), "existing")
}

run("transfer rejects moving a folder into itself") { f in
    let folder = try f.mkdir("Outer")
    let inner = try f.mkdir("Inner", in: folder)

    expectThrows(FileOperationError.cannotMoveIntoItself) {
        _ = try f.service.transfer([folder], into: inner)
    }
}

run("transfer within the same folder is a no-op for moves; copy keeps original") { f in
    let file = try f.write("original.txt", contents: "payload")

    let noOp = try f.service.transfer([file], into: f.root)
    check(noOp.isEmpty, "no-op move returns nothing")
    check(FileManager.default.fileExists(atPath: file.path), "original still in place")

    let destination = try f.mkdir("Backup")
    let copied = try f.service.transfer([file], into: destination, copy: true)
    expectEqual(copied.map(\.lastPathComponent), ["original.txt"])
    check(FileManager.default.fileExists(atPath: file.path), "original survives copy")
    expectEqual(try String(contentsOf: copied[0], encoding: .utf8), "payload")
}

run("Get Info metadata reports file details and permissions") { f in
    let file = try f.write("sample.txt", contents: "hello")

    let info = f.service.info(for: file)

    expectEqual(info?.name, "sample.txt")
    expectEqual(info?.size, 5)
    expectEqual(info?.isDirectory, false)
    check(info?.kind.isEmpty == false, "kind is populated")
    check(info?.created != nil, "created date is populated")
    check(info?.modified != nil, "modified date is populated")
    check(info?.owner != nil, "owner is populated")
    check(info?.permissions?.contains("(rw-") == true, "permissions include symbolic mode")
    check(info?.permissions?.hasPrefix("6") == true || info?.permissions?.hasPrefix("7") == true, "owner has read/write permission")
}

run("Folder summary totals nested files and folders") { f in
    let folder = try f.mkdir("SummaryRoot")
    _ = try f.write("a.txt", in: folder, contents: "12345")
    _ = try f.write("b.txt", in: folder, contents: "123")
    let nested = try f.mkdir("Nested", in: folder)
    _ = try f.write("c.txt", in: nested, contents: "1234")

    let summary = f.service.folderSummary(of: folder)

    expectEqual(summary?.totalBytes, 12)
    expectEqual(summary?.fileCount, 3)
    expectEqual(summary?.folderCount, 1)
}

run("transferWithRecords reports source and destination pairs for undo") { f in
    let destination = try f.mkdir("Destination")
    _ = try f.write("same.txt", in: destination, contents: "existing")
    let source = try f.write("same.txt", contents: "incoming")
    let other = try f.write("other.txt", contents: "other")

    let records = try f.service.transferWithRecords([source, other], into: destination)

    expectEqual(records.count, 2)
    expectEqual(records[0].source.standardizedFileURL.path, source.standardizedFileURL.path)
    expectEqual(records[0].destination.lastPathComponent, "same 2.txt")
    expectEqual(records[1].source.standardizedFileURL.path, other.standardizedFileURL.path)
    expectEqual(records[1].destination.lastPathComponent, "other.txt")
    check(!FileManager.default.fileExists(atPath: source.path), "source moved away")
}

run("trashWithRecords reports the Trash destination so undo can restore") { f in
    let file = try f.write("to-trash.txt", contents: "restore me")

    let records = try f.service.trashWithRecords([file])

    expectEqual(records.count, 1)
    guard let trashed = records.first?.trashed else {
        check(false, "no Trash URL returned")
        return
    }
    check(FileManager.default.fileExists(atPath: trashed.path), "item exists in Trash")
    check(!FileManager.default.fileExists(atPath: file.path), "original moved to Trash")
    // Keep the user's Trash clean.
    try? FileManager.default.removeItem(at: trashed)
}

run("Full Disk Access probe accepts readable paths, skips missing ones, rejects protected ones") { f in
    let readable = try f.write("probe.txt", contents: "ok")
    let missing = f.root.appendingPathComponent("does-not-exist").path

    check(FullDiskAccess.isGranted(probePaths: [readable.path]), "readable path counts as granted")
    check(FullDiskAccess.isGranted(probePaths: [missing, readable.path]), "missing path is skipped")
    check(!FullDiskAccess.isGranted(probePaths: [missing]), "only missing paths is not granted")
    check(!FullDiskAccess.isGranted(probePaths: []), "empty probe list is not granted")

    let denied = f.root.appendingPathComponent("denied.txt").path
    FileManager.default.createFile(atPath: denied, contents: Data())
    chmod(denied, 0o000)
    check(!FullDiskAccess.isGranted(probePaths: [denied]), "permission-denied path is not readable")
    check(FullDiskAccess.isGranted(probePaths: [denied, readable.path]), "protected path is skipped when a later path is readable")
    chmod(denied, 0o600)
}

run("totalBytes sums regular files recursively") { f in
    let folder = try f.mkdir("Sizes")
    _ = try f.write("one.bin", in: folder, contents: String(repeating: "a", count: 120))
    let nested = try f.mkdir("Nested", in: folder)
    _ = try f.write("two.bin", in: nested, contents: String(repeating: "b", count: 80))

    expectEqual(f.service.totalBytes(of: folder), 200)
    expectEqual(f.service.totalBytes(of: folder.appendingPathComponent("one.bin")), 120)
}

run("copyItemWithProgress copies recursively and reports cumulative progress") { f in
    let source = try f.mkdir("CopySource")
    _ = try f.write("big.bin", in: source, contents: String(repeating: "x", count: 200_000))
    let nested = try f.mkdir("Nested", in: source)
    _ = try f.write("small.txt", in: nested, contents: "hello")
    let link = source.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "big.bin")
    let destination = f.root.appendingPathComponent("CopyDestination")
    let recorder = ProgressRecorder()

    try f.service.copyItemWithProgress(from: source, to: destination) { bytes, name in
        recorder.values.append(bytes)
        recorder.names.append(name)
    }

    expectEqual(try String(contentsOf: destination.appendingPathComponent("big.bin"), encoding: .utf8).count, 200_000)
    expectEqual(try String(contentsOf: destination.appendingPathComponent("Nested/small.txt"), encoding: .utf8), "hello")
    expectEqual(try FileManager.default.destinationOfSymbolicLink(atPath: destination.appendingPathComponent("alias").path), "big.bin")
    expectEqual(recorder.values.last, 200_005)
    check(recorder.values.contains { $0 > 0 }, "reported intermediate progress")
    check(recorder.names.contains { $0 == "small.txt" }, "reported the current file name")
}

run("copyItemWithProgress cancels cleanly and removes the partial destination") { f in
    let source = try f.mkdir("CancelSource")
    _ = try f.write("big.bin", in: source, contents: String(repeating: "z", count: 2_000_000))
    let destination = f.root.appendingPathComponent("CancelDestination")
    let flag = CancellationFlag()
    do {
        try f.service.copyItemWithProgress(
            from: source,
            to: destination,
            shouldCancel: { flag.isSet }
        ) { _, _ in
            flag.set()
        }
        check(false, "expected CancellationError")
    } catch is CancellationError {
        check(!FileManager.default.fileExists(atPath: destination.path), "partial destination removed")
        check(FileManager.default.fileExists(atPath: source.path), "source remains intact")
    } catch {
        check(false, "unexpected error: \(error)")
    }
}

run("totalBytes stops scanning when cancelled") { f in
    let folder = try f.mkdir("CancelScan")
    for index in 0..<20 {
        _ = try f.write("file\(index).bin", in: folder, contents: String(repeating: "a", count: 100))
    }
    expectEqual(f.service.totalBytes(of: folder, shouldCancel: { true }), 0)
    expectEqual(f.service.totalBytes(of: folder), 2000)
}

run("makeItem treats symlinks to folders as browsable folders") { f in
    let target = try f.mkdir("Target")
    let link = f.root.appendingPathComponent("TargetLink")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "Target")
    let item = f.service.makeItem(at: link)
    check(item?.isSymlink == true, "symlink flag preserved")
    check(item?.isDirectory == true, "symlink to directory reports directory")
    check(item?.isBrowsableFolder == true, "symlink to directory is browsable")
    check(FileManager.default.fileExists(atPath: target.path), "target remains")

    _ = try f.write("file.txt")
    let fileLink = f.root.appendingPathComponent("FileLink")
    try FileManager.default.createSymbolicLink(atPath: fileLink.path, withDestinationPath: "file.txt")
    let fileItem = f.service.makeItem(at: fileLink)
    check(fileItem?.isBrowsableFolder == false, "symlink to file is not browsable")
}

run("root search matches visible top-level folders immediately and skips hidden root entries") { f in
    let root = URL(fileURLWithPath: "/")
    let start = Date()
    let hits = f.service.search(in: root, query: "Applications", limit: 1)
    check(hits.contains { $0.item.url.standardizedFileURL.path == "/Applications" }, "finds /Applications directly")
    check(Date().timeIntervalSince(start) < 2.0, "root match does not walk the whole volume")
    check(!hits.contains { $0.item.url.lastPathComponent.hasPrefix(".") }, "hidden root entries excluded")
}

run("search can be cancelled") { f in
    _ = try f.write("cancel-me.txt")
    check(f.service.search(in: f.root, query: "cancel", shouldCancel: { true }).isEmpty, "cancelled search returns no hits")
    expectEqual(f.service.search(in: f.root, query: "cancel").count, 1)
}

// MARK: - Summary

print("\n\(passed) checks passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
