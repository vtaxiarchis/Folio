import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers
import FolioCore

enum ViewMode: String, CaseIterable, Identifiable {
    case list
    case icons
    case column
    case gallery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: return "List"
        case .icons: return "Icons"
        case .column: return "Columns"
        case .gallery: return "Gallery"
        }
    }

    var symbol: String {
        switch self {
        case .list: return "list.bullet"
        case .icons: return "square.grid.2x2"
        case .column: return "rectangle.split.3x1"
        case .gallery: return "photo.on.rectangle"
        }
    }
}

struct ApplicationChoice: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDefault: Bool

    var id: URL { url }
}

private enum UndoAction {
    case rename(from: URL, to: URL)
    case removeCreated(urls: [URL])
    case trash(records: [TrashRecord])
    case move(records: [TransferRecord])
}

private struct UndoEntry {
    let name: String
    let action: UndoAction
}

private struct UndoFailure: LocalizedError {
    let message: String
    var keepsEntry: Bool = false

    var errorDescription: String? { message }
}

/// Result of replaying a history action: the URLs to select afterwards and the inverse action
/// that would reverse it (used to move the entry between the undo and redo stacks).
private struct UndoOutcome {
    let restored: [URL]
    let inverse: UndoAction?
}

private struct RecentFileRecord: Codable {
    var path: String
    var date: Date
}

@MainActor
final class BrowserModel: ObservableObject {
    /// Virtual location representing the Recents smart folder (never exists on disk).
    static let recentsPath = "/.folio/recents"
    static let recentsURL = URL(fileURLWithPath: recentsPath, isDirectory: true).standardizedFileURL

    static func isRecents(_ url: URL) -> Bool {
        URL(fileURLWithPath: url.path).standardizedFileURL.path == recentsPath
    }

    /// The user's Trash folder (`~/.Trash`), shown as a sidebar location.
    static let trashURL: URL = URL(
        fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".Trash", isDirectory: true).path
    ).standardizedFileURL

    static func isTrash(_ url: URL) -> Bool {
        URL(fileURLWithPath: url.path).standardizedFileURL.path == trashURL.path
    }

    /// The user's iCloud Drive root (`~/Library/Mobile Documents/com~apple~CloudDocs`).
    static var iCloudDriveRootURL: URL {
        URL(fileURLWithPath: FileManager.default.homeDirectoryForCurrentUser.path)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
            .standardizedFileURL
    }

    static func isInsideICloudDrive(_ url: URL) -> Bool {
        let path = URL(fileURLWithPath: url.path).standardizedFileURL.path
        let root = iCloudDriveRootURL.path
        return path == root || path.hasPrefix(root + "/")
    }

    private let service = FileSystemService()
    private let defaults = UserDefaults.standard

    // MARK: - Published state

    @Published private(set) var currentURL: URL
    @Published private(set) var items: [FileItem] = []
    @Published var selection: Set<URL> = []
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []

    @Published var viewMode: ViewMode {
        didSet { defaults.set(viewMode.rawValue, forKey: Keys.viewMode) }
    }
    @Published var sortField: SortField {
        didSet {
            defaults.set(sortField.rawValue, forKey: Keys.sortField)
            resort()
        }
    }
    @Published var sortAscending: Bool {
        didSet {
            defaults.set(sortAscending, forKey: Keys.sortAscending)
            resort()
        }
    }
    @Published var foldersOnTop: Bool {
        didSet {
            defaults.set(foldersOnTop, forKey: Keys.foldersOnTop)
            resort()
        }
    }
    @Published var showHidden: Bool {
        didSet {
            defaults.set(showHidden, forKey: Keys.showHidden)
            reloadPreservingSelection()
            if isSearchActive { scheduleSearch() }
        }
    }

    @Published var searchQuery: String = "" {
        didSet {
            if searchQuery != oldValue { scheduleSearch() }
        }
    }
    @Published private(set) var searchHits: [SearchHit] = []
    @Published private(set) var searchParents: [URL: URL] = [:]
    @Published private(set) var isSearching = false
    @Published private(set) var isLoadingDirectory = false
    @Published private(set) var recentParents: [URL: URL] = [:]
    @Published private(set) var recentFilesRevision = 0

    @Published var renamingURL: URL?
    @Published var errorMessage: String?
    @Published var isShowingGoToFolder = false
    @Published var isShowingGoPanel = false
    @Published var isSearchFieldFocused = false
    @Published var goToFolderPath = "" {
        didSet {
            if goToFolderPath != oldValue {
                updateGoToFolderSuggestions()
            }
        }
    }
    @Published private(set) var goToFolderSuggestions: [String] = []
    @Published private(set) var recentFolders: [URL] = []
    @Published var searchFocusRequest = 0
    @Published var keyboardScrollTarget: URL?
    @Published private(set) var freeSpaceText = ""
    @Published private(set) var volumeSpace: VolumeSpaceInfo?
    @Published private(set) var volumesRevision = 0

    // MARK: - Undo / Redo

    @Published private(set) var canUndo = false
    @Published private(set) var undoActionName: String?
    @Published private(set) var canRedo = false
    @Published private(set) var redoActionName: String?

    // MARK: - Transfer conflicts & progress

    @Published var conflictRequest: TransferConflictRequest?
    @Published private(set) var operationProgress: OperationProgressState?

    // MARK: - Permissions

    @Published private(set) var hasFullDiskAccess: Bool = FullDiskAccess.isGranted()
    @Published var isShowingPermissionPopup = false
    @Published private(set) var hasOpenedPermissionSettings = false
    @Published private(set) var permissionJustGranted = false

    // MARK: - Clipboard & Get Info

    @Published private(set) var clipboardURLs: [URL] = []
    @Published private(set) var clipboardIsCut = false
    @Published var infoItem: FileItem?
    @Published private(set) var infoDetails: FileInfo?
    @Published private(set) var infoSummary: FolderSummary?
    @Published private(set) var isLoadingInfo = false

    // MARK: - Private state

    private var watcher: DirectoryWatcher?
    private var volumesWatcher: DirectoryWatcher?
    private var searchTask: Task<Void, Never>?
    private var selectionAnchor: URL?
    private var permissionTimer: Timer?
    private var permissionDismissTask: Task<Void, Never>?
    private var clipboardChangeCount = -1
    private var infoTask: Task<Void, Never>?
    private var typeSelectBuffer = ""
    private var typeSelectTimestamp = Date.distantPast
    private var undoStack: [UndoEntry] = []
    private var redoStack: [UndoEntry] = []
    private let maxUndoDepth = 50
    private var conflictResolutionContinuation: CheckedContinuation<ConflictResolution, Never>?
    private var defaultConflictDecision: ConflictDecision?
    private var operationTask: Task<Void, Never>?
    private var operationToken: OperationCancellationToken?
    private var directoryLoadGeneration = 0
    private var directoryLoadTask: Task<Void, Never>?
    private var resortGeneration = 0
    private var resortTask: Task<Void, Never>?
    private var goToSuggestionsTask: Task<Void, Never>?
    private var recentFileRecords: [RecentFileRecord] = []

    private enum Keys {
        static let viewMode = "folio.viewMode"
        static let sortField = "folio.sortField"
        static let sortAscending = "folio.sortAscending"
        static let foldersOnTop = "folio.foldersOnTop"
        static let showHidden = "folio.showHidden"
        static let lastFolderPath = "folio.lastFolderPath"
        static let recentFolders = "folio.recentFolders"
        static let recentFiles = "folio.recentFiles"
        static let hasPromptedPermission = "folio.hasPromptedFullDiskAccess"
    }

    // MARK: - Init

    init() {
        let fileManager = FileManager.default
        let savedURL: URL? = defaults.string(forKey: Keys.lastFolderPath).flatMap { path -> URL? in
            if path == Self.recentsPath { return Self.recentsURL }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
            return Self.normalize(URL(fileURLWithPath: path))
        }
        currentURL = savedURL ?? Self.normalize(fileManager.homeDirectoryForCurrentUser)
        viewMode = ViewMode(rawValue: defaults.string(forKey: Keys.viewMode) ?? "") ?? .list
        sortField = defaults.string(forKey: Keys.sortField).flatMap(SortField.init(rawValue:)) ?? .name
        sortAscending = defaults.object(forKey: Keys.sortAscending) as? Bool ?? true
        foldersOnTop = defaults.object(forKey: Keys.foldersOnTop) as? Bool ?? true
        showHidden = defaults.bool(forKey: Keys.showHidden)

        if let data = defaults.data(forKey: Keys.recentFiles),
           let decoded = try? JSONDecoder().decode([RecentFileRecord].self, from: data) {
            recentFileRecords = decoded
        }

        startWatching()

        // Refresh the sidebar's Locations list when drives are mounted or ejected.
        let volumesURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        volumesWatcher = DirectoryWatcher(url: volumesURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.volumesRevision += 1
            }
        }

        recentFolders = (defaults.stringArray(forKey: Keys.recentFolders) ?? [])
            .map { Self.normalize(URL(fileURLWithPath: $0)) }
            .filter { url in
                var isDirectory: ObjCBool = false
                return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
            }
        recordRecentFolder(currentURL)
        loadInitialContents()
    }

    // MARK: - Derived state

    var sortOrder: FileSortOrder {
        FileSortOrder(field: sortField, ascending: sortAscending, foldersOnTop: foldersOnTop)
    }

    var isSearchActive: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isRecentsActive: Bool {
        Self.isRecents(currentURL)
    }

    var isTrashActive: Bool {
        Self.isTrash(currentURL)
    }

    var hasRecentFiles: Bool {
        !recentFileRecords.isEmpty
    }

    /// Folder shown beneath an item's name (for Search results and Recents).
    func parentURL(for item: FileItem) -> URL? {
        if isSearchActive { return searchParents[item.id] }
        if isRecentsActive { return recentParents[item.id] }
        return nil
    }

    var displayedItems: [FileItem] {
        isSearchActive ? searchHits.map(\.item) : items
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Whether a new folder can be created in the currently displayed location.
    var canCreateFolderInCurrentLocation: Bool {
        !isSearchActive && !isRecentsActive && !isTrashActive && !currentURL.path.hasPrefix("/System/")
    }

    var windowTitle: String {
        if isRecentsActive { return "Recents" }
        if isTrashActive { return "Trash" }
        return FileManager.default.displayName(atPath: currentURL.path)
    }

    var statusText: String {
        let all = displayedItems
        if isSearchActive {
            if isSearching { return "Searching in “\(windowTitle)”…" }
            let count = all.count
            let noun = count == 1 ? "result" : "results"
            return "\(count) \(noun) for “\(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))” in “\(windowTitle)”"
        }
        let total = all.count
        var text: String
        if isRecentsActive {
            text = "\(total) recent \(total == 1 ? "file" : "files")"
        } else {
            text = "\(total) \(total == 1 ? "item" : "items")"
        }
        if !selection.isEmpty && total > 0 {
            text += ", \(selection.count) selected"
        }
        if selection.count == 1, let id = selection.first, let item = all.first(where: { $0.id == id }) {
            var detail = item.kind
            if let size = item.size {
                detail += ", \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
            } else if item.isBrowsableFolder {
                detail = "Folder"
            }
            text += "  —  \(detail)"
        }
        return text
    }

    // MARK: - Loading

    private static func normalize(_ url: URL) -> URL {
        URL(fileURLWithPath: url.path).standardizedFileURL
    }

    /// System folders whose contents are combined with the primary folder, matching Finder's
    /// Applications view (which shows both /Applications and /System/Applications).
    private static let mergedSystemDirectories: [String: String] = [
        "/Applications": "/System/Applications",
        "/Applications/Utilities": "/System/Applications/Utilities",
    ]

    /// Extra system directories that should be merged into listings and searches of `directory`.
    private func mergedSystemDirectories(for directory: URL) -> [URL] {
        guard let path = Self.mergedSystemDirectories[directory.path] else { return [] }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return []
        }
        return [url]
    }

    /// Lists `directory`, merging `/System/Applications` into `/Applications` (and their Utilities
    /// folders) so the Applications favorite shows every installed app, system apps included.
    private func listContents(of directory: URL) throws -> [FileItem] {
        if Self.isRecents(directory) {
            return buildRecentItems()
        }
        let merged = try service.listContents(
            of: directory,
            merging: mergedSystemDirectories(for: directory),
            showHidden: showHidden
        )
        return merged.sorted(using: sortOrder)
    }

    /// Builds the Recents smart-folder listing from tracked opened/previewed files, newest
    /// first, skipping anything that has since been deleted.
    private func buildRecentItems() -> [FileItem] {
        var result: [FileItem] = []
        var parents: [URL: URL] = [:]
        for record in recentFileRecords {
            let url = Self.normalize(URL(fileURLWithPath: record.path))
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
                  let item = service.makeItem(at: url) else { continue }
            result.append(item)
            parents[item.id] = Self.normalize(url.deletingLastPathComponent())
        }
        recentParents = parents
        return result
    }

    // MARK: - Directory loading (off the main thread)

    private func nextDirectoryLoadGeneration() -> Int {
        directoryLoadTask?.cancel()
        directoryLoadGeneration += 1
        return directoryLoadGeneration
    }

    private func isCurrentDirectoryLoad(_ generation: Int) -> Bool {
        generation == directoryLoadGeneration
    }

    /// Lists a directory and sorts it on a background task so large folders never block the main
    /// thread. The Recents smart folder is built in memory from at most 50 tracked files.
    private func loadDirectory(
        _ directory: URL,
        showHidden: Bool,
        sortOrder: FileSortOrder
    ) async throws -> [FileItem] {
        if Self.isRecents(directory) {
            return buildRecentItems()
        }
        let merged = mergedSystemDirectories(for: directory)
        let service = self.service
        return try await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { throw CancellationError() }
            let contents = try service.listContents(of: directory, merging: merged, showHidden: showHidden)
            guard !Task.isCancelled else { throw CancellationError() }
            return contents.sorted(using: sortOrder)
        }.value
    }

    private func loadInitialContents() {
        if isRecentsActive {
            items = (try? listContents(of: currentURL)) ?? []
            freeSpaceText = ""
            return
        }
        let target = currentURL
        let hidden = showHidden
        let order = sortOrder
        let generation = nextDirectoryLoadGeneration()
        isLoadingDirectory = true
        directoryLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let newItems = try await self.loadDirectory(target, showHidden: hidden, sortOrder: order)
                guard !Task.isCancelled, self.isCurrentDirectoryLoad(generation) else { return }
                self.items = newItems
                self.isLoadingDirectory = false
                self.updateFreeSpace()
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, self.isCurrentDirectoryLoad(generation) else { return }
                self.isLoadingDirectory = false
                let home = Self.normalize(FileManager.default.homeDirectoryForCurrentUser)
                if home.path != target.path {
                    self.applyNavigation(to: home, items: [])
                    self.reloadPreservingSelection()
                } else {
                    self.items = []
                    self.updateFreeSpace()
                }
            }
        }
    }

    /// Reloads the current folder off the main thread, preserving selection (and optionally
    /// selecting newly created/restored URLs once the fresh listing arrives).
    func reloadPreservingSelection(selecting: Set<URL>? = nil) {
        if isRecentsActive {
            let fresh = buildRecentItems()
            items = fresh
            applyReloadSelection(fresh, selecting: selecting)
            freeSpaceText = ""
            return
        }
        let target = currentURL
        let hidden = showHidden
        let order = sortOrder
        let generation = nextDirectoryLoadGeneration()
        directoryLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let fresh = try await self.loadDirectory(target, showHidden: hidden, sortOrder: order)
                guard !Task.isCancelled,
                      self.isCurrentDirectoryLoad(generation),
                      self.currentURL.path == target.path else { return }
                self.items = fresh
                self.applyReloadSelection(fresh, selecting: selecting)
                self.updateFreeSpace()
                if self.isSearchActive { self.scheduleSearch() }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled,
                      self.isCurrentDirectoryLoad(generation),
                      self.currentURL.path == target.path else { return }
                let parent = Self.normalize(target.deletingLastPathComponent())
                if parent.path != target.path {
                    self.navigate(to: parent)
                } else {
                    self.items = []
                    self.selection = []
                }
            }
        }
    }

    private func applyReloadSelection(_ fresh: [FileItem], selecting: Set<URL>?) {
        let valid = Set(fresh.map(\.id))
        if let selecting {
            let visible = selecting.intersection(valid)
            if !visible.isEmpty {
                selection = visible
                selectionAnchor = visible.sorted { $0.path < $1.path }.first
                keyboardScrollTarget = selectionAnchor
                return
            }
        }
        selection.formIntersection(valid)
        if let anchor = selectionAnchor, !valid.contains(anchor) {
            selectionAnchor = selection.first
        }
        if let renaming = renamingURL, !valid.contains(renaming) {
            renamingURL = nil
        }
    }

    private func applyNavigation(to url: URL, items newItems: [FileItem]) {
        currentURL = url
        items = newItems
        selection = []
        selectionAnchor = nil
        renamingURL = nil
        clearSearch()
        defaults.set(url.path, forKey: Keys.lastFolderPath)
        recordRecentFolder(url)
        updateFreeSpace()
        startWatching()
    }

    private func recordRecentFolder(_ url: URL) {
        let normalized = Self.normalize(url)
        guard !Self.isRecents(normalized), !Self.isTrash(normalized) else { return }
        var updated = recentFolders.filter { $0.path != normalized.path }
        updated.insert(normalized, at: 0)
        if updated.count > 10 {
            updated = Array(updated.prefix(10))
        }
        if updated != recentFolders {
            recentFolders = updated
            defaults.set(updated.map(\.path), forKey: Keys.recentFolders)
        }
    }

    private func startWatching() {
        watcher?.stop()
        watcher = nil
        guard !isRecentsActive else { return }
        watcher = DirectoryWatcher(url: currentURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.reloadPreservingSelection()
            }
        }
    }

    private func updateFreeSpace() {
        if isRecentsActive {
            freeSpaceText = ""
            volumeSpace = nil
            return
        }
        let keys: Set<URLResourceKey> = [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeTotalCapacityKey,
            .volumeNameKey,
            .volumeIsInternalKey,
        ]
        let values = try? currentURL.resourceValues(forKeys: keys)
        // External volumes (and disk images) can report 0 for the important-usage capacity
        // and omit `volumeIsInternal`; fall back to the regular available capacity and the
        // mount location so their free-space widget still works.
        let importantAvailable = values?.volumeAvailableCapacityForImportantUsage ?? 0
        let regularAvailable = Int64(values?.volumeAvailableCapacity ?? 0)
        let available = max(importantAvailable, regularAvailable)
        let total = Int64(values?.volumeTotalCapacity ?? 0)
        if available > 0 {
            freeSpaceText = "\(ByteCountFormatter.string(fromByteCount: available, countStyle: .file)) available"
        } else {
            freeSpaceText = ""
        }
        if total > 0, available > 0 {
            let name = values?.volumeName ?? FileManager.default.displayName(atPath: currentURL.path)
            let isInternal = values?.volumeIsInternal ?? !currentURL.path.hasPrefix("/Volumes/")
            volumeSpace = VolumeSpaceInfo(
                name: name,
                totalBytes: total,
                availableBytes: available,
                isInternal: isInternal
            )
        } else {
            volumeSpace = nil
        }
    }

    // MARK: - Navigation

    private enum NavigationHistoryIntent {
        case push(record: Bool)
        case back
        case forward
    }

    func navigate(
        to url: URL,
        recordHistory: Bool = true,
        selecting: Set<URL>? = nil,
        scrollTarget: URL? = nil,
        preparing: (() -> Void)? = nil
    ) {
        let target = Self.normalize(url)
        guard target.path != currentURL.path else { return }
        beginNavigation(
            to: target,
            history: .push(record: recordHistory),
            selecting: selecting,
            scrollTarget: scrollTarget,
            preparing: preparing
        )
    }

    func goBack() {
        guard let destination = backStack.last else { return }
        beginNavigation(to: destination, history: .back, selecting: nil, scrollTarget: nil, preparing: nil)
    }

    func goForward() {
        guard let destination = forwardStack.last else { return }
        beginNavigation(to: destination, history: .forward, selecting: nil, scrollTarget: nil, preparing: nil)
    }

    func goToEnclosingFolder() {
        if isRecentsActive {
            navigate(to: homeFolderURL)
            return
        }
        let child = currentURL
        let parent = Self.normalize(child.deletingLastPathComponent())
        guard parent.path != child.path else { return }
        beginNavigation(
            to: parent,
            history: .push(record: true),
            selecting: [child],
            scrollTarget: child,
            preparing: nil
        )
    }

    func showInEnclosingFolder(_ item: FileItem) {
        let parent = Self.normalize(item.url.deletingLastPathComponent())
        if currentURL.path != parent.path {
            beginNavigation(
                to: parent,
                history: .push(record: true),
                selecting: [item.id],
                scrollTarget: item.id,
                preparing: nil
            )
        } else if displayedItems.contains(where: { $0.id == item.id }) {
            selection = [item.id]
            selectionAnchor = item.id
            keyboardScrollTarget = item.id
        }
    }

    private func beginNavigation(
        to target: URL,
        history: NavigationHistoryIntent,
        selecting: Set<URL>?,
        scrollTarget: URL?,
        preparing: (() -> Void)?
    ) {
        let hidden = showHidden
        let order = sortOrder
        let generation = nextDirectoryLoadGeneration()
        isLoadingDirectory = true
        directoryLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let newItems = try await self.loadDirectory(target, showHidden: hidden, sortOrder: order)
                guard !Task.isCancelled, self.isCurrentDirectoryLoad(generation) else { return }
                self.isLoadingDirectory = false
                switch history {
                case .push(let record):
                    if record {
                        self.backStack.append(self.currentURL)
                        self.forwardStack.removeAll()
                    }
                case .back:
                    if self.backStack.last?.path == target.path {
                        self.backStack.removeLast()
                    }
                    self.forwardStack.append(self.currentURL)
                case .forward:
                    if self.forwardStack.last?.path == target.path {
                        self.forwardStack.removeLast()
                    }
                    self.backStack.append(self.currentURL)
                }
                preparing?()
                self.applyNavigation(to: target, items: newItems)
                self.applyNavigationSelection(newItems, selecting: selecting, scrollTarget: scrollTarget)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, self.isCurrentDirectoryLoad(generation) else { return }
                self.isLoadingDirectory = false
                self.errorMessage = self.friendlyMessage(for: error, url: target)
            }
        }
    }

    private func applyNavigationSelection(_ newItems: [FileItem], selecting: Set<URL>?, scrollTarget: URL?) {
        guard let selecting, !selecting.isEmpty else {
            if let scrollTarget, newItems.contains(where: { $0.id == scrollTarget }) {
                keyboardScrollTarget = scrollTarget
            }
            return
        }
        let visible = selecting.intersection(Set(newItems.map(\.id)))
        if !visible.isEmpty {
            selection = visible
            selectionAnchor = visible.sorted { $0.path < $1.path }.first
            keyboardScrollTarget = scrollTarget ?? selectionAnchor
        } else if let scrollTarget, newItems.contains(where: { $0.id == scrollTarget }) {
            keyboardScrollTarget = scrollTarget
        }
    }

    // MARK: - Go Menu & Go to Folder

    private var homeFolderURL: URL {
        Self.normalize(FileManager.default.homeDirectoryForCurrentUser)
    }

    func goToHome() {
        navigate(to: homeFolderURL)
    }

    func goToDesktop() {
        navigate(to: homeFolderURL.appendingPathComponent("Desktop", isDirectory: true))
    }

    func goToDocuments() {
        navigate(to: homeFolderURL.appendingPathComponent("Documents", isDirectory: true))
    }

    func goToDownloads() {
        navigate(to: homeFolderURL.appendingPathComponent("Downloads", isDirectory: true))
    }

    func goToApplications() {
        navigate(to: URL(fileURLWithPath: "/Applications", isDirectory: true))
    }

    func goToComputer() {
        navigate(to: URL(fileURLWithPath: "/", isDirectory: true))
    }

    func goToUtilities() {
        let applicationsUtilities = URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true)
        if FileManager.default.fileExists(atPath: applicationsUtilities.path) {
            navigate(to: applicationsUtilities)
        } else {
            navigate(to: URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true))
        }
    }

    var isNetworkAvailable: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: "/Network", isDirectory: &isDirectory) && isDirectory.boolValue
    }

    func goToNetwork() {
        guard isNetworkAvailable else {
            errorMessage = "The Network folder isn’t available on this Mac."
            return
        }
        navigate(to: URL(fileURLWithPath: "/Network", isDirectory: true))
    }

    var isInICloudDrive: Bool {
        Self.isInsideICloudDrive(currentURL)
    }

    var isICloudDriveAvailable: Bool {
        guard hasFullDiskAccess else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: Self.iCloudDriveRootURL.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    func goToICloudDrive() {
        guard isICloudDriveAvailable else {
            errorMessage = "iCloud Drive isn’t available. Enable Full Disk Access and make sure iCloud Drive is set up in System Settings."
            return
        }
        navigate(to: Self.iCloudDriveRootURL)
    }

    func recentFolderTitle(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        let duplicates = recentFolders.filter { FileManager.default.displayName(atPath: $0.path) == name }.count
        return duplicates > 1 ? "\(name) — \(url.deletingLastPathComponent().path)" : name
    }

    func clearRecentFolders() {
        recentFolders = []
        defaults.removeObject(forKey: Keys.recentFolders)
    }

    func requestGoToFolder() {
        goToFolderPath = ""
        goToFolderSuggestions = []
        isShowingGoToFolder = true
    }

    func performGoToFolder() {
        let raw = goToFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let url = resolveGoToFolderInput(raw)
        isShowingGoToFolder = false
        goToFolderSuggestions = []
        openResolvedURL(url, rawInput: raw)
    }

    private func openResolvedURL(_ url: URL, rawInput: String) {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            navigate(to: url)
        } else if FileManager.default.fileExists(atPath: url.path) {
            showInEnclosingFolder(FileItem(url: url, name: url.lastPathComponent, isDirectory: false))
        } else {
            errorMessage = "The folder “\(rawInput)” doesn’t exist."
        }
    }

    // MARK: - Go Popover Panel

    func toggleGoPanel() {
        if !isShowingGoPanel {
            goToFolderPath = ""
            goToFolderSuggestions = []
        }
        isShowingGoPanel.toggle()
    }

    func closeGoPanel() {
        isShowingGoPanel = false
        goToFolderPath = ""
        goToFolderSuggestions = []
    }

    /// Dismisses the Go panel and runs a navigation action from it.
    func goFromPanel(_ action: () -> Void) {
        closeGoPanel()
        action()
    }

    /// Jumps directly to a typed path submitted from the Go panel.
    func goFromPanelToTypedPath() {
        let raw = goToFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let url = resolveGoToFolderInput(raw)
        closeGoPanel()
        openResolvedURL(url, rawInput: raw)
    }

    /// Jumps directly to a clicked autocomplete suggestion in the Go panel.
    func goFromPanel(toFolderPath path: String) {
        let url = resolveGoToFolderInput(path)
        closeGoPanel()
        openResolvedURL(url, rawInput: path)
    }

    /// Closes the popover and opens the full Go to Folder sheet instead.
    func openGoToFolderSheetFromPanel() {
        closeGoPanel()
        DispatchQueue.main.async { [weak self] in
            self?.requestGoToFolder()
        }
    }

    private func resolveGoToFolderInput(_ raw: String) -> URL {
        let expanded = (raw as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return Self.normalize(URL(fileURLWithPath: expanded))
        }
        // Plain relative paths resolve from Home, so “Desktop” or “Documents/Projects” work just
        // like the suggestions list.
        return Self.normalize(homeFolderURL.appendingPathComponent(expanded))
    }

    private func updateGoToFolderSuggestions() {
        goToSuggestionsTask?.cancel()
        let raw = goToFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            goToFolderSuggestions = []
            return
        }
        let homePath = homeFolderURL.path
        goToSuggestionsTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 70_000_000)
            guard !Task.isCancelled else { return }
            let results = await Task.detached(priority: .userInitiated) {
                Self.computeGoToFolderSuggestions(raw: raw, homePath: homePath)
            }.value
            guard !Task.isCancelled, let self,
                  self.goToFolderPath.trimmingCharacters(in: .whitespacesAndNewlines) == raw,
                  self.isShowingGoToFolder || self.isShowingGoPanel else { return }
            self.goToFolderSuggestions = results
        }
    }

    /// Computes Go to Folder autocomplete suggestions off the main thread.
    nonisolated private static func computeGoToFolderSuggestions(raw: String, homePath: String) -> [String] {
        let expanded = (raw as NSString).expandingTildeInPath
        let isAbsolute = expanded.hasPrefix("/")
        let basePath = isAbsolute ? expanded : homePath + "/" + expanded
        let hadTilde = raw.hasPrefix("~")
        // expandingTildeInPath may drop a trailing slash, so trust what the user typed.
        let hasTrailingSlash = raw.hasSuffix("/")

        let directoryPath: String
        let namePrefix: String
        if hasTrailingSlash {
            directoryPath = basePath
            namePrefix = ""
        } else {
            directoryPath = (basePath as NSString).deletingLastPathComponent
            namePrefix = (basePath as NSString).lastPathComponent
        }

        let directoryURL = URL(fileURLWithPath: directoryPath.isEmpty ? "/" : directoryPath, isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directoryURL.path) else {
            return []
        }

        let abbreviateHome = hadTilde || !isAbsolute
        let lowerPrefix = namePrefix.lowercased()
        var results: [String] = []

        for name in names {
            if name.hasPrefix(".") && !namePrefix.hasPrefix(".") { continue }
            if !lowerPrefix.isEmpty && !name.lowercased().hasPrefix(lowerPrefix) { continue }
            let fullPath = (directoryPath as NSString).appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            var suggestion = fullPath
            if abbreviateHome && fullPath.hasPrefix(homePath) {
                suggestion = "~" + String(fullPath.dropFirst(homePath.count))
            }
            if suggestion == raw { continue }
            results.append(suggestion)
        }

        results.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        return Array(results.prefix(8))
    }

    // MARK: - Sorting

    private func resort() {
        // Recents keeps its recency ordering instead of column sorting.
        guard !isRecentsActive else { return }
        resortTask?.cancel()
        resortGeneration += 1
        let generation = resortGeneration
        let snapshot = items
        let order = sortOrder
        resortTask = Task { @MainActor [weak self] in
            let sorted = await Task.detached(priority: .userInitiated) {
                snapshot.sorted(using: order)
            }.value
            guard !Task.isCancelled, let self, self.resortGeneration == generation else { return }
            // Discard the result if the folder contents changed while sorting.
            guard self.items.count == snapshot.count,
                  zip(self.items, snapshot).allSatisfy({ $0.id == $1.id }) else { return }
            self.items = sorted
        }
    }

    func toggleSort(_ field: SortField) {
        if sortField == field {
            sortAscending.toggle()
        } else {
            sortField = field
            sortAscending = field.defaultAscending
        }
    }

    // MARK: - Selection

    func select(_ item: FileItem, modifiers: NSEvent.ModifierFlags = []) {
        let all = displayedItems
        // Ignore stale taps from a row that is no longer visible (e.g. the second click of a
        // double-click that already navigated into a folder).
        guard all.contains(where: { $0.id == item.id }) else { return }
        if modifiers.contains(.shift), let anchor = selectionAnchor,
           let anchorIndex = all.firstIndex(where: { $0.id == anchor }),
           let index = all.firstIndex(where: { $0.id == item.id }) {
            let range = min(anchorIndex, index)...max(anchorIndex, index)
            selection = Set(all[range].map(\.id))
            return
        }
        if modifiers.contains(.command) {
            if selection.contains(item.id) {
                selection.remove(item.id)
            } else {
                selection.insert(item.id)
            }
            selectionAnchor = item.id
            return
        }
        selection = [item.id]
        selectionAnchor = item.id
    }

    func clearSelection() {
        selection = []
        selectionAnchor = nil
    }

    /// Replaces the selection while a rubber-band (marquee) drag is in progress.
    func applyMarqueeSelection(_ ids: Set<URL>, anchor: URL?) {
        if selection != ids {
            selection = ids
        }
        selectionAnchor = anchor
    }

    func moveSelection(by delta: Int, extending: Bool = false) {
        let all = displayedItems
        guard !all.isEmpty else { return }
        let currentIndex: Int
        if let anchor = selectionAnchor, let index = all.firstIndex(where: { $0.id == anchor }) {
            currentIndex = index
        } else if let index = all.firstIndex(where: { selection.contains($0.id) }) {
            currentIndex = index
        } else {
            currentIndex = delta > 0 ? -1 : all.count
        }
        let nextIndex = max(0, min(all.count - 1, currentIndex + delta))
        let next = all[nextIndex]
        if extending {
            if selectionAnchor == nil {
                selectionAnchor = all[max(0, min(all.count - 1, currentIndex))].id
            }
            if let anchor = selectionAnchor, let anchorIndex = all.firstIndex(where: { $0.id == anchor }) {
                let range = min(anchorIndex, nextIndex)...max(anchorIndex, nextIndex)
                selection = Set(all[range].map(\.id))
            } else {
                selection = [next.id]
            }
        } else {
            selection = [next.id]
            selectionAnchor = next.id
        }
        keyboardScrollTarget = next.id
    }

    /// Resolves context-menu actions: operate on the whole selection when the clicked row is part of it.
    func targets(for item: FileItem) -> [FileItem] {
        if selection.contains(item.id) {
            return displayedItems.filter { selection.contains($0.id) }
        }
        return [item]
    }

    /// Items inside `/System` live on the read-only system volume and can't be renamed, duplicated
    /// or trashed from Folio.
    func canModify(_ item: FileItem) -> Bool {
        !item.url.path.hasPrefix("/System/")
    }

    private func selectedItems() -> [FileItem] {
        displayedItems.filter { selection.contains($0.id) }
    }

    var primarySelection: FileItem? {
        if let anchor = selectionAnchor, selection.contains(anchor), let match = displayedItems.first(where: { $0.id == anchor }) {
            return match
        }
        return displayedItems.first { selection.contains($0.id) }
    }

    // MARK: - Opening

    func open(_ item: FileItem) {
        if item.isBrowsableFolder {
            navigate(to: item.url)
        } else {
            recordRecentFile(item.url)
            NSWorkspace.shared.open(item.url)
        }
    }

    func openSelection() {
        let targets = selectedItems()
        guard !targets.isEmpty else { return }
        if targets.count == 1 {
            open(targets[0])
            return
        }
        for item in targets {
            if !item.isBrowsableFolder {
                recordRecentFile(item.url, refresh: false)
            }
            NSWorkspace.shared.open(item.url)
        }
        if isRecentsActive {
            reloadPreservingSelection()
        }
    }

    // MARK: - File operations

    func newFolder() {
        guard !isSearchActive else { return }
        guard !isRecentsActive else {
            errorMessage = "Folders can’t be created in Recents. Open a folder first."
            return
        }
        if currentURL.path.hasPrefix("/System/") {
            errorMessage = "Folio can’t create folders in “\(windowTitle)” because it’s a read-only system location."
            return
        }
        if isTrashActive {
            errorMessage = "Folders can’t be created in the Trash."
            return
        }
        do {
            let url = Self.normalize(try service.createFolder(in: currentURL))
            registerUndo("New Folder", .removeCreated(urls: [url]))
            reloadPreservingSelection()
            selection = [url]
            selectionAnchor = url
            keyboardScrollTarget = url
            renamingURL = url
        } catch {
            errorMessage = friendlyMessage(for: error, url: currentURL)
        }
    }

    func beginRename(_ item: FileItem? = nil) {
        guard let target = item ?? primarySelection else { return }
        guard canModify(target) else {
            errorMessage = "“\(target.name)” is part of macOS and can’t be renamed."
            return
        }
        selection = [target.id]
        selectionAnchor = target.id
        renamingURL = target.id
    }

    func commitRename(url: URL, newName: String) {
        guard renamingURL == url else { return }
        renamingURL = nil
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != url.lastPathComponent else { return }
        do {
            let newURL = Self.normalize(try service.rename(url, to: trimmed))
            registerUndo("Rename", .rename(from: url, to: newURL))
            renameRecentPaths(from: [url], to: [newURL])
            reloadPreservingSelection(selecting: [newURL])
        } catch {
            errorMessage = friendlyMessage(for: error, url: url)
        }
    }

    func cancelRename() {
        renamingURL = nil
    }

    func duplicate(_ items: [FileItem]? = nil) {
        let targets = items ?? selectedItems()
        guard !targets.isEmpty else { return }
        if let blocked = targets.first(where: { !canModify($0) }) {
            errorMessage = "“\(blocked.name)” is part of macOS and can’t be duplicated."
            return
        }
        guard canStartFileOperation() else { return }
        let urls = targets.map(\.url)
        operationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let createdURLs = await self.runDuplicate(urls: urls)
            if !createdURLs.isEmpty {
                self.registerUndo("Duplicate", .removeCreated(urls: createdURLs))
            }
            self.reloadPreservingSelection(selecting: Set(createdURLs))
            self.finishOperation()
        }
    }

    func trash(_ items: [FileItem]? = nil) {
        let targets = items ?? selectedItems()
        guard !targets.isEmpty else { return }
        if isTrashActive {
            errorMessage = "Items in the Trash can’t be moved to the Trash again."
            return
        }
        if let blocked = targets.first(where: { !canModify($0) }) {
            errorMessage = "“\(blocked.name)” is part of macOS and can’t be moved to the Trash."
            return
        }
        guard canStartFileOperation() else { return }
        renamingURL = nil
        let urls = targets.map(\.url)
        let ids = Set(targets.map(\.id))
        operationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let records = await self.runTrash(urls: urls)
            if !records.isEmpty {
                self.registerUndo("Move to Trash", .trash(records: records))
                self.removeRecentPaths(records.map(\.original))
            }
            self.selection.subtract(ids)
            self.selectionAnchor = self.selection.first
            self.reloadPreservingSelection()
            self.finishOperation()
        }
    }

    func copyPath(_ items: [FileItem]? = nil) {
        let targets = items ?? selectedItems()
        guard !targets.isEmpty else { return }
        let text = targets.map(\.url.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func revealInFinder(_ items: [FileItem]? = nil) {
        let targets = items ?? selectedItems()
        guard !targets.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url))
    }

    /// Copies the POSIX path of any URL (sidebar location, breadcrumb component, current folder).
    func copyPath(of url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    /// Reveals an arbitrary folder URL in Finder.
    func revealInFinder(url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Quick Look

    func toggleQuickLook() {
        let targets = selectedItems()
        guard !targets.isEmpty else { return }
        recordRecentFilesFromPreview(targets)
        QuickLookCoordinator.shared.toggle(urls: targets.map(\.url))
    }

    func toggleQuickLook(items: [FileItem]) {
        guard !items.isEmpty else { return }
        recordRecentFilesFromPreview(items)
        QuickLookCoordinator.shared.toggle(urls: items.map(\.url))
    }

    private func recordRecentFilesFromPreview(_ items: [FileItem]) {
        let files = items.filter { !$0.isDirectory }
        guard !files.isEmpty else { return }
        for item in files {
            recordRecentFile(item.url, refresh: false)
        }
        if isRecentsActive {
            reloadPreservingSelection()
        }
    }

    // MARK: - Search

    func requestSearchFocus() {
        searchFocusRequest += 1
    }

    private func clearSearch() {
        searchTask?.cancel()
        if searchQuery.isEmpty {
            searchHits = []
            searchParents = [:]
            isSearching = false
        } else {
            searchQuery = ""
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchHits = []
            searchParents = [:]
            isSearching = false
            return
        }
        if isRecentsActive {
            // Recents isn't a real folder: filter the recent file list live instead.
            let recentItems = buildRecentItems()
            let matched = recentItems.filter { $0.name.localizedCaseInsensitiveContains(query) }
            searchHits = matched.map { item in
                SearchHit(item: item, parentURL: recentParents[item.id] ?? item.url.deletingLastPathComponent())
            }
            searchParents = Dictionary(searchHits.map { ($0.item.url, $0.parentURL) }, uniquingKeysWith: { first, _ in first })
            isSearching = false
            selection.formIntersection(Set(searchHits.map(\.id)))
            if let anchor = selectionAnchor, !selection.contains(anchor) {
                selectionAnchor = selection.first
            }
            return
        }
        isSearching = true
        let directory = currentURL
        let directories = [directory] + mergedSystemDirectories(for: directory)
        let hidden = showHidden
        let service = self.service
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let hits = await Task.detached(priority: .userInitiated) {
                service.search(in: directories, query: query, showHidden: hidden) {
                    Task.isCancelled
                }
            }.value
            guard !Task.isCancelled else { return }
            guard let self,
                  self.currentURL == directory,
                  self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            self.searchHits = hits
            self.searchParents = Dictionary(hits.map { ($0.item.url, $0.parentURL) }, uniquingKeysWith: { first, _ in first })
            self.isSearching = false
            self.selection.formIntersection(Set(hits.map(\.id)))
            if let anchor = self.selectionAnchor, !self.selection.contains(anchor) {
                self.selectionAnchor = self.selection.first
            }
        }
    }

    // MARK: - Drag & drop

    /// Handles file URLs dropped onto the window or a folder row. Returns `true` when the drop is accepted.
    @discardableResult
    func handleDrop(providers: [NSItemProvider], into destination: URL, copy: Bool = false) -> Bool {
        let identifiers = [UTType.fileURL.identifier, UTType.url.identifier]
        let matching = providers.filter { provider in
            identifiers.contains { provider.hasItemConformingToTypeIdentifier($0) }
        }
        guard !matching.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var collected: [URL] = []

        for provider in matching {
            guard let identifier = identifiers.first(where: { provider.hasItemConformingToTypeIdentifier($0) }) else { continue }
            group.enter()
            provider.loadItem(forTypeIdentifier: identifier, options: nil) { item, _ in
                defer { group.leave() }
                let url: URL?
                switch item {
                case let data as Data:
                    url = URL(dataRepresentation: data, relativeTo: nil)
                case let urlValue as URL:
                    url = urlValue
                case let nsURL as NSURL:
                    url = nsURL as URL
                case let string as String:
                    url = URL(string: string) ?? URL(fileURLWithPath: string)
                default:
                    url = nil
                }
                if let url, url.isFileURL {
                    lock.lock()
                    collected.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            let sources = collected.map { Self.normalize($0) }
            Task { @MainActor [weak self] in
                self?.finishDrop(sources: sources, into: destination, copy: copy)
            }
        }
        return true
    }

    private func finishDrop(sources: [URL], into destination: URL, copy: Bool) {
        guard !sources.isEmpty else { return }
        let target = Self.normalize(destination)
        if Self.isRecents(target) {
            errorMessage = "Choose a folder before dropping items. Recents is a smart view, not a folder."
            return
        }
        if Self.isTrash(target) {
            if copy {
                errorMessage = "Items can’t be copied into the Trash."
                return
            }
            let candidates = sources.filter { !Self.isTrash($0.deletingLastPathComponent()) }
            guard !candidates.isEmpty, canStartFileOperation() else { return }
            operationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let records = await self.runTrash(urls: candidates)
                if !records.isEmpty {
                    self.registerUndo("Move to Trash", .trash(records: records))
                    self.removeRecentPaths(records.map(\.original))
                }
                self.reloadPreservingSelection()
                self.finishOperation()
            }
            return
        }
        guard canStartFileOperation() else { return }
        let undoName = copy ? "Copy" : "Move"
        operationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let records = await self.runTransfer(
                sources: sources,
                into: target,
                copy: copy,
                operationTitle: copy ? "Copying" : "Moving"
            )
            self.completeTransfer(records: records, copy: copy, undoName: undoName)
            self.finishOperation()
        }
    }

    // MARK: - Clipboard (Copy / Cut / Paste)

    var hasPasteableItems: Bool {
        !clipboardContents().urls.isEmpty
    }

    func copySelection() {
        let targets = selectedItems()
        guard !targets.isEmpty else { return }
        writeToPasteboard(targets.map(\.url), cut: false)
    }

    func cutSelection() {
        let targets = selectedItems()
        guard !targets.isEmpty else { return }
        if let blocked = targets.first(where: { !canModify($0) }) {
            errorMessage = "“\(blocked.name)” is part of macOS and can’t be moved."
            return
        }
        writeToPasteboard(targets.map(\.url), cut: true)
    }

    private func writeToPasteboard(_ urls: [URL], cut: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        clipboardURLs = urls
        clipboardIsCut = cut
        clipboardChangeCount = pasteboard.changeCount
    }

    /// Resolves what should be pasted. If the system pasteboard changed since Folio wrote to it
    /// (for example the user copied something in Finder), the system pasteboard wins and the
    /// operation downgrades to a copy.
    private func clipboardContents() -> (urls: [URL], isCut: Bool) {
        let pasteboard = NSPasteboard.general
        if !clipboardURLs.isEmpty, pasteboard.changeCount == clipboardChangeCount {
            return (clipboardURLs, clipboardIsCut)
        }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [NSURL])?
            .map { ($0 as URL).standardizedFileURL } ?? []
        return (urls, false)
    }

    /// Pastes copied/cut items into `destination` (the current folder by default). With
    /// `move: true` (⌥⌘V) the items are moved instead of copied.
    func paste(into destination: URL? = nil, move: Bool = false) {
        let targetDirectory = Self.normalize(destination ?? currentURL)
        if Self.isRecents(targetDirectory) {
            errorMessage = "Choose a folder before pasting items. Recents is a smart view, not a folder."
            return
        }
        if Self.isTrash(targetDirectory) {
            errorMessage = "Items can’t be pasted into the Trash."
            return
        }
        if targetDirectory.path.hasPrefix("/System/") {
            errorMessage = "Folio can’t paste items into “\(FileManager.default.displayName(atPath: targetDirectory.path))” because it’s a read-only system location."
            return
        }
        let contents = clipboardContents()
        guard !contents.urls.isEmpty else { return }
        guard canStartFileOperation() else { return }
        let sources = contents.urls
        let shouldMove = move || contents.isCut
        let undoName = shouldMove ? "Move" : "Paste"
        operationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let records = await self.runTransfer(
                sources: sources,
                into: targetDirectory,
                copy: !shouldMove,
                operationTitle: shouldMove ? "Moving" : "Copying"
            )
            if shouldMove {
                // Consume the clipboard after a move so the same items aren't moved twice.
                NSPasteboard.general.clearContents()
                self.clipboardURLs = []
                self.clipboardIsCut = false
                self.clipboardChangeCount = NSPasteboard.general.changeCount
            }
            self.completeTransfer(records: records, copy: !shouldMove, undoName: undoName)
            self.finishOperation()
        }
    }

    // MARK: - Conflict-aware transfer & progress

    private func canStartFileOperation() -> Bool {
        if operationTask != nil {
            errorMessage = "Another file operation is already in progress. Wait for it to finish."
            return false
        }
        return true
    }

    @discardableResult
    private func beginOperation(
        title: String,
        detail: String,
        totalItems: Int,
        usesBytes: Bool
    ) -> UUID {
        let id = UUID()
        defaultConflictDecision = nil
        operationToken = OperationCancellationToken()
        operationProgress = OperationProgressState(
            id: id,
            title: title,
            detail: detail,
            completedBytes: 0,
            totalBytes: 0,
            completedItems: 0,
            totalItems: totalItems,
            usesBytes: usesBytes
        )
        return id
    }

    private func updateOperation(
        id: UUID,
        detail: String? = nil,
        completedBytes: Int64? = nil,
        totalBytes: Int64? = nil,
        completedItems: Int? = nil,
        totalItems: Int? = nil,
        isCancelling: Bool? = nil
    ) {
        guard var progress = operationProgress, progress.id == id else { return }
        if let detail { progress.detail = detail }
        if let completedBytes { progress.completedBytes = completedBytes }
        if let totalBytes { progress.totalBytes = totalBytes }
        if let completedItems { progress.completedItems = completedItems }
        if let totalItems { progress.totalItems = totalItems }
        if let isCancelling { progress.isCancelling = isCancelling }
        operationProgress = progress
    }

    /// Asks the running copy/move/duplicate/trash operation to stop after the current chunk.
    /// Any partially copied item is removed, while already completed items keep their undo entry.
    func cancelCurrentOperation() {
        guard let token = operationToken, !token.isCancelled else { return }
        token.cancel()
        if let progress = operationProgress {
            updateOperation(id: progress.id, isCancelling: true)
        }
        // If the operation is suspended on a collision dialog, dismiss it so the loop can exit.
        if let continuation = conflictResolutionContinuation {
            conflictResolutionContinuation = nil
            conflictRequest = nil
            continuation.resume(returning: ConflictResolution(decision: .skip, applyToAll: false))
        }
    }

    private func finishOperation() {
        operationProgress = nil
        conflictRequest = nil
        conflictResolutionContinuation = nil
        defaultConflictDecision = nil
        operationToken = nil
        operationTask = nil
    }

    /// Presents the replace / keep both / skip dialog and suspends the running operation until
    /// the user chooses. If "apply to all" was checked earlier in this operation, returns
    /// immediately with that choice.
    func resolveConflict(_ decision: ConflictDecision, applyToAll: Bool) {
        guard let continuation = conflictResolutionContinuation else {
            conflictRequest = nil
            return
        }
        if applyToAll {
            defaultConflictDecision = decision
        }
        conflictResolutionContinuation = nil
        conflictRequest = nil
        continuation.resume(returning: ConflictResolution(decision: decision, applyToAll: applyToAll))
    }

    private func askConflict(source: URL, destination: URL, isMove: Bool) async -> ConflictResolution {
        if let defaultConflictDecision {
            return ConflictResolution(decision: defaultConflictDecision, applyToAll: false)
        }
        let request = TransferConflictRequest(
            sourceURL: source,
            destinationURL: destination,
            isMove: isMove
        )
        return await withCheckedContinuation { continuation in
            conflictResolutionContinuation = continuation
            conflictRequest = request
        }
    }

    private func runTransfer(
        sources: [URL],
        into targetDirectory: URL,
        copy: Bool,
        operationTitle: String
    ) async -> [TransferRecord] {
        let target = Self.normalize(targetDirectory)
        var candidates: [URL] = []
        for raw in sources {
            let source = Self.normalize(raw)
            if !copy && source.deletingLastPathComponent().path == target.path { continue }
            if target.path == source.path || target.path.hasPrefix(source.path + "/") {
                errorMessage = friendlyMessage(for: FileOperationError.cannotMoveIntoItself, url: target)
                continue
            }
            candidates.append(source)
        }
        guard !candidates.isEmpty else { return [] }

        let itemNoun = candidates.count == 1 ? "item" : "items"
        let operationID = beginOperation(
            title: "\(operationTitle) \(candidates.count) \(itemNoun)",
            detail: "Preparing…",
            totalItems: candidates.count,
            usesBytes: true
        )

        guard let token = operationToken else { return [] }
        let service = self.service
        let sizes: [Int64] = await Task.detached(priority: .userInitiated) {
            candidates.map { service.totalBytes(of: $0, shouldCancel: { token.isCancelled }) }
        }.value
        if token.isCancelled {
            updateOperation(id: operationID, isCancelling: true)
            return []
        }
        let totalBytes = sizes.reduce(0, +)
        updateOperation(
            id: operationID,
            detail: candidates.first?.lastPathComponent ?? "",
            totalBytes: totalBytes
        )

        var records: [TransferRecord] = []
        var baseBytes: Int64 = 0
        var completedItems = 0

        for (index, source) in candidates.enumerated() {
            if token.isCancelled { break }
            let size = sizes[index]
            let candidateDestination = target.appendingPathComponent(source.lastPathComponent)
            var destination = candidateDestination

            if FileManager.default.fileExists(atPath: destination.path) {
                if copy && source.deletingLastPathComponent().path == target.path {
                    // Copying an item back into its own folder auto-renames (like Finder).
                    destination = service.uniqueDestination(for: source, in: target)
                } else {
                    let resolution = await askConflict(
                        source: source,
                        destination: candidateDestination,
                        isMove: !copy
                    )
                    if token.isCancelled { break }
                    switch resolution.decision {
                    case .skip:
                        baseBytes += size
                        completedItems += 1
                        updateOperation(
                            id: operationID,
                            detail: "Skipped “\(source.lastPathComponent)”",
                            completedBytes: baseBytes,
                            completedItems: completedItems
                        )
                        continue
                    case .keepBoth:
                        destination = service.uniqueDestination(for: source, in: target)
                    case .replace:
                        do {
                            try await Task.detached(priority: .userInitiated) {
                                try FileManager.default.removeItem(at: candidateDestination)
                            }.value
                        } catch {
                            errorMessage = friendlyMessage(for: error, url: candidateDestination)
                            baseBytes += size
                            completedItems += 1
                            updateOperation(
                                id: operationID,
                                completedBytes: baseBytes,
                                completedItems: completedItems
                            )
                            continue
                        }
                    }
                }
            }

            updateOperation(
                id: operationID,
                detail: "“\(source.lastPathComponent)”",
                completedBytes: baseBytes,
                completedItems: completedItems
            )
            do {
                try await performItemTransfer(
                    service: service,
                    source: source,
                    destination: destination,
                    copy: copy,
                    operationID: operationID,
                    operationTitle: operationTitle,
                    baseBytes: baseBytes,
                    totalBytes: totalBytes,
                    completedItems: completedItems,
                    token: token
                )
                records.append(TransferRecord(source: source, destination: destination))
            } catch is CancellationError {
                break
            } catch {
                errorMessage = friendlyMessage(for: error, url: source)
            }
            baseBytes += size
            completedItems += 1
            updateOperation(
                id: operationID,
                detail: source.lastPathComponent,
                completedBytes: baseBytes,
                completedItems: completedItems
            )
        }
        return records
    }

    private func performItemTransfer(
        service: FileSystemService,
        source: URL,
        destination: URL,
        copy: Bool,
        operationID: UUID,
        operationTitle: String,
        baseBytes: Int64,
        totalBytes: Int64,
        completedItems: Int,
        token: OperationCancellationToken
    ) async throws {
        let progressHandler: @Sendable (Int64, String?) -> Void = { [weak self] copied, fileName in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let detail: String
                if let fileName {
                    detail = "“\(fileName)”"
                } else {
                    detail = operationTitle
                }
                self.updateOperation(
                    id: operationID,
                    detail: detail,
                    completedBytes: baseBytes + copied,
                    totalBytes: totalBytes,
                    completedItems: completedItems
                )
            }
        }
        try await Task.detached(priority: .userInitiated) {
            if copy {
                try service.copyItemWithProgress(
                    from: source,
                    to: destination,
                    shouldCancel: { token.isCancelled },
                    progress: progressHandler
                )
            } else {
                try service.moveItemWithProgress(
                    from: source,
                    to: destination,
                    shouldCancel: { token.isCancelled },
                    progress: progressHandler
                )
            }
        }.value
    }

    private func completeTransfer(records: [TransferRecord], copy: Bool, undoName: String) {
        if !records.isEmpty {
            if copy {
                registerUndo(undoName, .removeCreated(urls: records.map(\.destination)))
            } else {
                registerUndo(undoName, .move(records: records))
                renameRecentPaths(from: records.map(\.source), to: records.map(\.destination))
            }
        }
        reloadPreservingSelection(selecting: Set(records.map { Self.normalize($0.destination) }))
    }

    private func runDuplicate(urls: [URL]) async -> [URL] {
        let sources = urls.map(Self.normalize)
        guard !sources.isEmpty else { return [] }
        let itemNoun = sources.count == 1 ? "item" : "items"
        let operationID = beginOperation(
            title: "Duplicating \(sources.count) \(itemNoun)",
            detail: "Preparing…",
            totalItems: sources.count,
            usesBytes: true
        )
        guard let token = operationToken else { return [] }
        let service = self.service
        let sizes: [Int64] = await Task.detached(priority: .userInitiated) {
            sources.map { service.totalBytes(of: $0, shouldCancel: { token.isCancelled }) }
        }.value
        if token.isCancelled {
            updateOperation(id: operationID, isCancelling: true)
            return []
        }
        let totalBytes = sizes.reduce(0, +)
        updateOperation(
            id: operationID,
            detail: sources.first?.lastPathComponent ?? "",
            totalBytes: totalBytes
        )

        var createdURLs: [URL] = []
        var baseBytes: Int64 = 0
        var completedItems = 0
        for (index, source) in sources.enumerated() {
            if token.isCancelled { break }
            let destination = service.uniqueCopyURL(for: source)
            updateOperation(
                id: operationID,
                detail: "“\(source.lastPathComponent)”",
                completedBytes: baseBytes,
                completedItems: completedItems
            )
            do {
                try await performItemTransfer(
                    service: service,
                    source: source,
                    destination: destination,
                    copy: true,
                    operationID: operationID,
                    operationTitle: "Duplicating",
                    baseBytes: baseBytes,
                    totalBytes: totalBytes,
                    completedItems: completedItems,
                    token: token
                )
                createdURLs.append(Self.normalize(destination))
            } catch is CancellationError {
                break
            } catch {
                errorMessage = friendlyMessage(for: error, url: source)
            }
            baseBytes += sizes[index]
            completedItems += 1
            updateOperation(
                id: operationID,
                detail: source.lastPathComponent,
                completedBytes: baseBytes,
                completedItems: completedItems
            )
        }
        return createdURLs
    }

    private func runTrash(urls: [URL]) async -> [TrashRecord] {
        let sources = urls.map(Self.normalize)
        guard !sources.isEmpty else { return [] }
        let itemNoun = sources.count == 1 ? "item" : "items"
        let operationID = beginOperation(
            title: "Moving \(sources.count) \(itemNoun) to Trash",
            detail: "Preparing…",
            totalItems: sources.count,
            usesBytes: false
        )
        guard let token = operationToken else { return [] }
        let service = self.service
        var records: [TrashRecord] = []
        var completedItems = 0
        for source in sources {
            if token.isCancelled { break }
            updateOperation(
                id: operationID,
                detail: "“\(source.lastPathComponent)”",
                completedItems: completedItems
            )
            do {
                let newRecords = try await Task.detached(priority: .userInitiated) {
                    try service.trashWithRecords([source])
                }.value
                records.append(contentsOf: newRecords)
            } catch {
                errorMessage = friendlyMessage(for: error, url: source)
            }
            completedItems += 1
            updateOperation(
                id: operationID,
                detail: source.lastPathComponent,
                completedItems: completedItems
            )
        }
        return records
    }

    // MARK: - Recent Files (Recents smart folder)

    private func recordRecentFile(_ url: URL, refresh: Bool = true) {
        let normalized = Self.normalize(url)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return
        }
        recentFileRecords.removeAll { $0.path == normalized.path }
        recentFileRecords.insert(RecentFileRecord(path: normalized.path, date: Date()), at: 0)
        if recentFileRecords.count > 50 {
            recentFileRecords = Array(recentFileRecords.prefix(50))
        }
        persistRecentFiles()
        if refresh && isRecentsActive {
            reloadPreservingSelection()
        }
    }

    private func persistRecentFiles() {
        if let data = try? JSONEncoder().encode(recentFileRecords) {
            defaults.set(data, forKey: Keys.recentFiles)
        }
        recentFilesRevision += 1
    }

    private func removeRecentPaths(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let paths = Set(urls.map { Self.normalize($0).path })
        let before = recentFileRecords.count
        recentFileRecords.removeAll { paths.contains($0.path) }
        if recentFileRecords.count != before {
            persistRecentFiles()
        }
    }

    /// Updates tracked recent file paths after a rename or move (keeping their original dates).
    private func renameRecentPaths(from sources: [URL], to destinations: [URL]) {
        guard !sources.isEmpty, sources.count == destinations.count else { return }
        let map = Dictionary(
            zip(sources.map { Self.normalize($0).path }, destinations.map { Self.normalize($0).path }),
            uniquingKeysWith: { _, new in new }
        )
        var changed = false
        for index in recentFileRecords.indices {
            if let updated = map[recentFileRecords[index].path] {
                recentFileRecords[index].path = updated
                changed = true
            }
        }
        guard changed else { return }
        var seen = Set<String>()
        recentFileRecords = recentFileRecords.filter { seen.insert($0.path).inserted }
        persistRecentFiles()
    }

    /// Removes selected (or supplied) items from the Recents list without touching the files.
    func removeFromRecents(_ items: [FileItem]? = nil) {
        let targets = items ?? selectedItems()
        guard !targets.isEmpty else { return }
        removeRecentPaths(targets.map(\.url))
        if isRecentsActive {
            reloadPreservingSelection()
        }
    }

    func clearRecentFiles() {
        guard !recentFileRecords.isEmpty else { return }
        recentFileRecords = []
        recentParents = [:]
        persistRecentFiles()
        if isRecentsActive {
            selection = []
            selectionAnchor = nil
            reloadPreservingSelection()
        }
    }

    // MARK: - Undo

    /// True whenever an editable text field owns the keyboard (search, inline rename, Go to
    /// Folder, the Go panel path field, or the info sheet), so ⌘Z/⌘⇧Z/⌘C/⌘X/⌘V/⌘A target text
    /// instead of files. Explicit state avoids stale AppKit field-editor responders.
    var isEditingText: Bool {
        renamingURL != nil
            || isSearchFieldFocused
            || isShowingGoToFolder
            || isShowingGoPanel
            || infoItem != nil
    }

    private func registerUndo(_ name: String, _ action: UndoAction) {
        undoStack.append(UndoEntry(name: name, action: action))
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
        // Any new file operation invalidates the redo branch.
        redoStack.removeAll()
        updateHistoryState()
    }

    private func updateHistoryState() {
        canUndo = !undoStack.isEmpty
        undoActionName = undoStack.last?.name
        canRedo = !redoStack.isEmpty
        redoActionName = redoStack.last?.name
    }

    /// Undoes the latest file operation (New Folder, Rename, Duplicate, Move to Trash, Paste,
    /// Cut/Move, drag-and-drop Move/Copy). Text-field undo is routed separately by the Edit menu.
    func undo() {
        guard let entry = undoStack.last else { return }
        do {
            let outcome = try performUndo(entry.action)
            undoStack.removeLast()
            if let inverse = outcome.inverse {
                redoStack.append(UndoEntry(name: entry.name, action: inverse))
                if redoStack.count > maxUndoDepth {
                    redoStack.removeFirst(redoStack.count - maxUndoDepth)
                }
            }
            updateHistoryState()
            applyHistoryOutcome(outcome)
        } catch let failure as UndoFailure where failure.keepsEntry {
            // Recoverable (for example permissions): keep the entry so ⌘Z can be retried.
            errorMessage = "Couldn’t undo \(entry.name.lowercased()): \(failure.localizedDescription)"
        } catch {
            undoStack.removeLast()
            updateHistoryState()
            errorMessage = "Couldn’t undo \(entry.name.lowercased()): \(error.localizedDescription)"
        }
    }

    /// Re-applies the most recently undone file operation (⌘⇧Z). Works for New Folder, Rename,
    /// Duplicate, Move to Trash, Paste, Cut/Move and drag-and-drop Move/Copy.
    func redo() {
        guard let entry = redoStack.last else { return }
        do {
            let outcome = try performUndo(entry.action)
            redoStack.removeLast()
            if let inverse = outcome.inverse {
                undoStack.append(UndoEntry(name: entry.name, action: inverse))
                if undoStack.count > maxUndoDepth {
                    undoStack.removeFirst(undoStack.count - maxUndoDepth)
                }
            }
            updateHistoryState()
            applyHistoryOutcome(outcome)
        } catch let failure as UndoFailure where failure.keepsEntry {
            // Recoverable (for example permissions): keep the entry so ⌘⇧Z can be retried.
            errorMessage = "Couldn’t redo \(entry.name.lowercased()): \(failure.localizedDescription)"
        } catch {
            redoStack.removeLast()
            updateHistoryState()
            errorMessage = "Couldn’t redo \(entry.name.lowercased()): \(error.localizedDescription)"
        }
    }

    private func applyHistoryOutcome(_ outcome: UndoOutcome) {
        var isDirectory: ObjCBool = false
        let restoredIDs = Set(outcome.restored.map(Self.normalize))
        if FileManager.default.fileExists(atPath: currentURL.path, isDirectory: &isDirectory), isDirectory.boolValue {
            reloadPreservingSelection(selecting: restoredIDs)
        } else {
            navigate(to: homeFolderURL)
        }
    }

    private func performUndo(_ action: UndoAction) throws -> UndoOutcome {
        switch action {
        case .rename(let from, let to):
            guard FileManager.default.fileExists(atPath: to.path) else {
                throw UndoFailure(message: "“\(to.lastPathComponent)” no longer exists.")
            }
            let parent = from.deletingLastPathComponent()
            if from.path.lowercased() == to.path.lowercased() {
                // Case-only rename on a case-insensitive volume: go through a temporary name.
                let temporary = parent.appendingPathComponent(".folio-undo-\(UUID().uuidString)")
                try FileManager.default.moveItem(at: to, to: temporary)
                do {
                    try FileManager.default.moveItem(at: temporary, to: from)
                } catch {
                    try? FileManager.default.moveItem(at: temporary, to: to)
                    throw error
                }
                renameRecentPaths(from: [to], to: [from])
                return UndoOutcome(restored: [from], inverse: .rename(from: to, to: from))
            }
            var destination = from
            if FileManager.default.fileExists(atPath: destination.path) {
                destination = service.uniqueDestination(for: to, in: parent)
            }
            try FileManager.default.moveItem(at: to, to: destination)
            renameRecentPaths(from: [to], to: [destination])
            return UndoOutcome(restored: [destination], inverse: .rename(from: to, to: destination))

        case .removeCreated(let urls):
            let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !existing.isEmpty else {
                throw UndoFailure(message: "the items created by this action are no longer there.")
            }
            let records = try service.trashWithRecords(existing)
            removeRecentPaths(existing)
            return UndoOutcome(
                restored: [],
                inverse: records.isEmpty ? nil : .trash(records: records)
            )

        case .trash(let records):
            var restored: [URL] = []
            for record in records {
                guard let trashed = record.trashed else {
                    throw UndoFailure(message: "“\(record.original.lastPathComponent)” didn’t report a Trash location.")
                }
                guard FileManager.default.fileExists(atPath: trashed.path) else {
                    if !FullDiskAccess.isGranted() {
                        throw UndoFailure(
                            message: "Folio needs Full Disk Access to restore items from the Trash. Enable it from the status bar, then try again.",
                            keepsEntry: true
                        )
                    }
                    throw UndoFailure(message: "“\(record.original.lastPathComponent)” is no longer in the Trash.")
                }
                let parent = record.original.deletingLastPathComponent()
                var destination = record.original
                if FileManager.default.fileExists(atPath: destination.path) {
                    destination = service.uniqueDestination(for: record.original, in: parent)
                }
                try FileManager.default.moveItem(at: trashed, to: destination)
                restored.append(destination)
            }
            for url in restored {
                recordRecentFile(url, refresh: false)
            }
            return UndoOutcome(
                restored: restored,
                inverse: restored.isEmpty ? nil : .removeCreated(urls: restored)
            )

        case .move(let records):
            var restored: [URL] = []
            for record in records {
                guard FileManager.default.fileExists(atPath: record.destination.path) else {
                    throw UndoFailure(message: "“\(record.destination.lastPathComponent)” is no longer where it was moved.")
                }
                let parent = record.source.deletingLastPathComponent()
                var destination = record.source
                if FileManager.default.fileExists(atPath: destination.path) {
                    destination = service.uniqueDestination(for: record.source, in: parent)
                }
                try FileManager.default.moveItem(at: record.destination, to: destination)
                restored.append(destination)
            }
            if restored.count == records.count {
                renameRecentPaths(from: records.map(\.destination), to: restored)
            }
            let inverseRecords = zip(records, restored).map { record, restoredURL in
                TransferRecord(source: record.destination, destination: restoredURL)
            }
            return UndoOutcome(
                restored: restored,
                inverse: inverseRecords.isEmpty ? nil : .move(records: inverseRecords)
            )
        }
    }

    // MARK: - Get Info

    func showInfo(_ item: FileItem? = nil) {
        guard let target = item ?? primarySelection else { return }
        infoTask?.cancel()
        infoItem = target
        infoDetails = nil
        infoSummary = nil
        isLoadingInfo = true
        let url = target.url
        let service = self.service
        infoTask = Task { [weak self] in
            let details = await Task.detached(priority: .userInitiated) {
                service.info(for: url)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.infoDetails = details
            if details?.isDirectory == true {
                let summary = await Task.detached(priority: .utility) {
                    service.folderSummary(of: url)
                }.value
                guard !Task.isCancelled else { return }
                self.infoSummary = summary
            }
            self.isLoadingInfo = false
        }
    }

    func infoSheetDidDisappear() {
        infoTask?.cancel()
        infoTask = nil
        infoDetails = nil
        infoSummary = nil
        isLoadingInfo = false
    }

    func dismissInfo() {
        infoItem = nil
        infoSheetDidDisappear()
    }

    // MARK: - Open With / Terminal

    func applicationChoices(for item: FileItem) -> [ApplicationChoice] {
        let workspace = NSWorkspace.shared
        let defaultApp = workspace.urlForApplication(toOpen: item.url)?.standardizedFileURL
        var seen = Set<URL>()
        var urls: [URL] = []
        if let defaultApp, seen.insert(defaultApp).inserted {
            urls.append(defaultApp)
        }
        for appURL in workspace.urlsForApplications(toOpen: item.url) {
            let normalized = appURL.standardizedFileURL
            if seen.insert(normalized).inserted {
                urls.append(normalized)
            }
        }
        return urls.map { appURL in
            let displayName = FileManager.default.displayName(atPath: appURL.path)
            let name = displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName
            return ApplicationChoice(url: appURL, name: name, isDefault: appURL == defaultApp)
        }
        .sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func open(_ items: [FileItem], withApplicationAt appURL: URL) {
        guard !items.isEmpty else { return }
        let files = items.filter { !$0.isDirectory }
        for item in files {
            recordRecentFile(item.url, refresh: false)
        }
        if isRecentsActive && !files.isEmpty {
            reloadPreservingSelection()
        }
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(items.map(\.url), withApplicationAt: appURL, configuration: configuration) { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                let appName = FileManager.default.displayName(atPath: appURL.path)
                self?.errorMessage = "Couldn’t open the selection with “\(appName)”: \(error.localizedDescription)"
            }
        }
    }

    func openInTerminal(_ url: URL) {
        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        guard FileManager.default.fileExists(atPath: terminalURL.path) else {
            errorMessage = "Terminal.app couldn’t be found."
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: terminalURL, configuration: configuration) { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                self?.errorMessage = "Couldn’t open Terminal here: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Select All & Type Select

    func selectAll() {
        let all = displayedItems
        guard !all.isEmpty else { return }
        selection = Set(all.map(\.id))
        selectionAnchor = all.first?.id
        keyboardScrollTarget = all.first?.id
    }

    /// Incremental keyboard selection: typing letters jumps to the first matching name, and
    /// repeating the same letter cycles through matching items.
    func typeSelect(_ text: String) {
        let now = Date()
        if now.timeIntervalSince(typeSelectTimestamp) > 1.0 {
            typeSelectBuffer = text
        } else {
            typeSelectBuffer += text
        }
        typeSelectTimestamp = now

        let all = displayedItems
        guard !all.isEmpty else { return }
        var buffer = typeSelectBuffer.lowercased()
        let repeatedCharacter = buffer.count > 1 && buffer.allSatisfy { $0 == buffer.first }
        var matches = all.filter { $0.name.lowercased().hasPrefix(buffer) }

        if matches.isEmpty, buffer.count > 1, let last = buffer.last {
            // No name matches the full buffer: restart from the most recent character.
            buffer = String(last)
            typeSelectBuffer = String(last)
            matches = all.filter { $0.name.lowercased().hasPrefix(buffer) }
        }
        guard !matches.isEmpty else { return }

        let next: FileItem
        if repeatedCharacter,
           let anchor = selectionAnchor,
           let currentIndex = all.firstIndex(where: { $0.id == anchor }),
           let nextMatch = matches.first(where: { match in
               guard let matchIndex = all.firstIndex(where: { $0.id == match.id }) else { return false }
               return matchIndex > currentIndex
           }) {
            next = nextMatch
        } else {
            next = matches[0]
        }

        selection = [next.id]
        selectionAnchor = next.id
        keyboardScrollTarget = next.id
    }

    // MARK: - Volumes (Eject)

    /// Returns `true` for mounted external drives, disk images and other ejectable volumes that
    /// live under `/Volumes`.
    func isEjectableVolume(_ url: URL) -> Bool {
        let normalized = Self.normalize(url)
        guard normalized.deletingLastPathComponent().path == "/Volumes" else { return false }
        let values = try? normalized.resourceValues(forKeys: [.isVolumeKey, .volumeIsInternalKey])
        return values?.isVolume == true && values?.volumeIsInternal != true
    }

    /// Unmounts and ejects a drive/disk image, or reports why it couldn't be ejected.
    func ejectVolume(_ url: URL) {
        let volumeURL = Self.normalize(url)
        let volumeName = FileManager.default.displayName(atPath: volumeURL.path)
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: volumeURL)
            volumesRevision += 1
            let volumePath = volumeURL.path
            if currentURL.path == volumePath || currentURL.path.hasPrefix(volumePath + "/") {
                navigate(to: FileManager.default.homeDirectoryForCurrentUser)
            } else {
                reloadPreservingSelection()
            }
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSPOSIXErrorDomain && nsError.code == EBUSY {
                errorMessage = "“\(volumeName)” couldn’t be ejected because it’s in use. Close files or apps using it and try again."
            } else {
                errorMessage = "“\(volumeName)” couldn’t be ejected. \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Permissions (Full Disk Access)

    /// Called when the main window appears. Shows the one-time Full Disk Access popup if Folio
    /// doesn't have access yet and hasn't asked before.
    func promptForPermissionsIfNeeded() {
        let granted = FullDiskAccess.isGranted()
        hasFullDiskAccess = granted
        if granted {
            // Access is in place: arm the one-time prompt again in case the permission is ever
            // lost later (for example after replacing the app with a new build).
            defaults.set(false, forKey: Keys.hasPromptedPermission)
            return
        }
        guard !defaults.bool(forKey: Keys.hasPromptedPermission) else { return }
        defaults.set(true, forKey: Keys.hasPromptedPermission)
        presentPermissionPopup()
    }

    /// Opens the permission popup on demand (status bar button / app menu).
    func showPermissionPopup() {
        hasFullDiskAccess = FullDiskAccess.isGranted()
        permissionJustGranted = false
        hasOpenedPermissionSettings = false
        isShowingPermissionPopup = true
        if !hasFullDiskAccess {
            startPermissionPolling()
        }
    }

    private func presentPermissionPopup() {
        permissionJustGranted = false
        hasOpenedPermissionSettings = false
        isShowingPermissionPopup = true
        startPermissionPolling()
    }

    func dismissPermissionPopup() {
        isShowingPermissionPopup = false
        stopPermissionPolling()
        permissionJustGranted = false
        hasOpenedPermissionSettings = false
    }

    /// Opens System Settings directly at the Full Disk Access pane.
    func openFullDiskAccessSettings() {
        hasOpenedPermissionSettings = true
        startPermissionPolling()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"),
           NSWorkspace.shared.open(url) {
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }

    /// Reveals the running app bundle in Finder so it can be dragged into the Full Disk Access list.
    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    /// Relaunches Folio, which is useful if macOS has not applied a newly granted permission yet.
    func restartApp() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor [weak self] in
                if error == nil {
                    NSApp.terminate(nil)
                } else {
                    self?.errorMessage = "Folio couldn’t restart automatically. Quit and open it again."
                }
            }
        }
    }

    /// Called when Folio becomes active again (for example after toggling Full Disk Access).
    func appDidBecomeActive() {
        guard !hasFullDiskAccess else { return }
        if FullDiskAccess.isGranted() {
            markFullDiskAccessGranted()
        }
    }

    func permissionSheetDidDisappear() {
        stopPermissionPolling()
        permissionJustGranted = false
    }

    private func startPermissionPolling() {
        guard permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.hasFullDiskAccess else { return }
                if FullDiskAccess.isGranted() {
                    self.markFullDiskAccessGranted()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func stopPermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        permissionDismissTask?.cancel()
        permissionDismissTask = nil
    }

    private func markFullDiskAccessGranted() {
        let changed = !hasFullDiskAccess
        hasFullDiskAccess = true
        permissionJustGranted = true
        defaults.set(false, forKey: Keys.hasPromptedPermission)
        stopPermissionPolling()
        if changed {
            // Retry whatever folder is currently shown now that protected locations are readable.
            reloadPreservingSelection()
        }
        guard isShowingPermissionPopup else { return }
        permissionDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled, let self, self.hasFullDiskAccess else { return }
            self.isShowingPermissionPopup = false
            self.permissionJustGranted = false
            self.hasOpenedPermissionSettings = false
        }
    }

    // MARK: - Errors

    private func friendlyMessage(for error: Error, url: URL) -> String {
        if let operationError = error as? FileOperationError {
            return operationError.errorDescription ?? "The operation couldn’t be completed."
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
                return "Folio doesn’t have permission to access “\(url.lastPathComponent)”."
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
                return "“\(url.lastPathComponent)” couldn’t be found. It may have been moved or deleted."
            default:
                break
            }
        }
        return error.localizedDescription
    }
}
