import AppKit
import SwiftUI
import UniformTypeIdentifiers
import FolioCore

enum ColumnLayout {
    static let width: CGFloat = 236
    static let spacing: CGFloat = 2
}

struct ColumnSnapshot: Identifiable {
    let url: URL
    let items: [FileItem]

    var id: URL { url }
}

/// Caches listings for the ancestor columns and refreshes them off the main thread.
@MainActor
final class ColumnAncestorLoader: ObservableObject {
    @Published private(set) var columns: [ColumnSnapshot] = []

    private var cache: [URL: [FileItem]] = [:]
    private var loadGeneration = 0
    private var loadTask: Task<Void, Never>?

    init(ancestors: [URL]) {
        // Start with the right column structure immediately; listings load asynchronously in
        // `load(ancestors:showHidden:sortOrder:)` so opening column view never blocks on I/O.
        columns = ancestors.map { ColumnSnapshot(url: $0, items: []) }
    }

    func cache(url: URL, items: [FileItem]) {
        cache[url] = items
    }

    /// Immediately publishes whatever is cached for the new ancestor chain (so navigating in
    /// column view never flashes), then refreshes the listings in the background.
    func load(ancestors: [URL], showHidden: Bool, sortOrder: FileSortOrder) {
        loadTask?.cancel()
        loadGeneration += 1
        let generation = loadGeneration

        columns = ancestors.map { ColumnSnapshot(url: $0, items: cache[$0] ?? []) }

        let service = FileSystemService()
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            var snapshots: [ColumnSnapshot] = []
            var refreshed: [URL: [FileItem]] = [:]
            for url in ancestors {
                if Task.isCancelled { return }
                let items = ((try? service.listContents(of: url, showHidden: showHidden)) ?? [])
                    .sorted(using: sortOrder)
                refreshed[url] = items
                snapshots.append(ColumnSnapshot(url: url, items: items))
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.loadGeneration == generation else { return }
                for (url, items) in refreshed {
                    self.cache[url] = items
                }
                self.columns = snapshots
            }
        }
    }
}

struct ColumnView: View {
    @ObservedObject var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool
    @StateObject private var loader: ColumnAncestorLoader

    init(model: BrowserModel, fileAreaFocused: FocusState<Bool>.Binding) {
        _model = ObservedObject(wrappedValue: model)
        _fileAreaFocused = fileAreaFocused
        let ancestors = Self.ancestors(for: model)
        _loader = StateObject(wrappedValue: ColumnAncestorLoader(ancestors: ancestors))
    }

    private static let horizontalScrollbarReserve: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            let hasHorizontalOverflow = (CGFloat(loader.columns.count + 1) * ColumnLayout.width) > geometry.size.width
            let scrollbarReserve = hasHorizontalOverflow ? Self.horizontalScrollbarReserve : 0
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 0) {
                            ForEach(loader.columns) { snapshot in
                                AncestorColumnPane(
                                    snapshot: snapshot,
                                    pathChildURL: pathChildURL(for: snapshot.url),
                                    onActivate: { item in
                                        activate(item, from: snapshot)
                                    },
                                    onFocus: focusFileArea
                                )
                                .frame(width: ColumnLayout.width, height: geometry.size.height - scrollbarReserve, alignment: .topLeading)
                                .id(snapshot.url)
                            }

                            ActiveColumnPane(
                                model: model,
                                onFocus: focusFileArea,
                                onOpen: openActive
                            )
                                .frame(
                                    width: activeColumnWidth(availableWidth: geometry.size.width),
                                    height: geometry.size.height - scrollbarReserve,
                                    alignment: .topLeading
                                )
                                .id(model.currentURL)
                        }
                        .frame(minWidth: geometry.size.width, alignment: .topLeading)
                    }
                    .scrollIndicators(.visible)
                    .frame(height: geometry.size.height - scrollbarReserve)

                    // Clear strip so the horizontal scrollbar sits clearly above the status bar.
                    Color.clear
                        .frame(height: scrollbarReserve)
                }
                .onAppear {
                    scrollToActive(proxy, animated: false)
                }
                .onChange(of: model.currentURL) { _, _ in
                    scrollToActive(proxy, animated: true)
                    reloadAncestors()
                }
                .onChange(of: model.isSearchActive) { _, _ in
                    reloadAncestors()
                    scrollToActive(proxy, animated: false)
                }
                .onChange(of: model.showHidden) { _, _ in
                    reloadAncestors()
                }
                .onChange(of: model.sortField) { _, _ in
                    reloadAncestors()
                }
                .onChange(of: model.sortAscending) { _, _ in
                    reloadAncestors()
                }
                .onChange(of: model.foldersOnTop) { _, _ in
                    reloadAncestors()
                }
                .onChange(of: loader.columns.count) { _, _ in
                    DispatchQueue.main.async {
                        scrollToActive(proxy, animated: false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            cacheActiveColumn()
            reloadAncestors()
        }
        .onChange(of: model.items) { _, _ in
            cacheActiveColumn()
        }
    }

    private func focusFileArea() {
        fileAreaFocused = true
    }

    private func cacheActiveColumn() {
        guard !model.isRecentsActive, !model.isSearchActive else { return }
        loader.cache(url: model.currentURL, items: model.displayedItems)
    }

    private func activeColumnWidth(availableWidth: CGFloat) -> CGFloat {
        let ancestorsWidth = CGFloat(loader.columns.count) * ColumnLayout.width
        return max(ColumnLayout.width, availableWidth - ancestorsWidth)
    }

    private func pathChildURL(for ancestorURL: URL) -> URL? {
        let chain = ColumnView.chain(for: model.currentURL)
        guard let index = chain.firstIndex(of: ancestorURL), index + 1 < chain.count else {
            return nil
        }
        return chain[index + 1]
    }

    private func reloadAncestors() {
        let ancestors = Self.ancestors(for: model)
        loader.load(
            ancestors: ancestors,
            showHidden: model.showHidden,
            sortOrder: model.sortOrder
        )
    }

    private func scrollToActive(_ proxy: ScrollViewProxy, animated: Bool) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeInOut(duration: 0.16)) {
                    proxy.scrollTo(model.currentURL, anchor: .trailing)
                }
            } else {
                proxy.scrollTo(model.currentURL, anchor: .trailing)
            }
        }
    }

    // MARK: - Column chain navigation

    static func chain(for url: URL) -> [URL] {
        let normalized = URL(fileURLWithPath: url.path).standardizedFileURL
        let parts = normalized.path.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return [normalized] }
        var result: [URL] = [URL(fileURLWithPath: "/", isDirectory: true)]
        var path = ""
        for part in parts.dropLast() {
            path += "/" + part
            result.append(URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL)
        }
        result.append(normalized)
        return result
    }

    static func ancestors(for model: BrowserModel) -> [URL] {
        guard !model.isRecentsActive, !model.isSearchActive,
              !isInTrash(model.currentURL) else {
            return []
        }
        let chain = chain(for: model.currentURL)
        return Array(chain.dropLast())
    }

    static func isInTrash(_ url: URL) -> Bool {
        let path = URL(fileURLWithPath: url.path).standardizedFileURL.path
        let trashPath = BrowserModel.trashURL.path
        return path == trashPath || path.hasPrefix(trashPath + "/")
    }

    private func openActive(_ item: FileItem) {
        focusFileArea()
        if item.isBrowsableFolder {
            navigateFromColumn(to: item.url)
        } else {
            model.open(item)
        }
    }

    private func activate(_ item: FileItem, from snapshot: ColumnSnapshot) {
        focusFileArea()
        if item.isBrowsableFolder {
            navigateFromColumn(to: item.url, cachedColumn: (snapshot.url, snapshot.items))
        } else {
            loader.cache(url: snapshot.url, items: snapshot.items)
            navigateFromColumn(
                to: snapshot.url,
                cachedColumn: (snapshot.url, snapshot.items),
                selecting: [item.id],
                scrollTarget: item.id
            )
        }
    }

    /// Navigates within column view, pre-populating cached ancestor columns for the destination
    /// so the new columns appear immediately without a layout jump.
    private func navigateFromColumn(
        to destination: URL,
        cachedColumn: (URL, [FileItem])? = nil,
        selecting: Set<URL>? = nil,
        scrollTarget: URL? = nil
    ) {
        let target = URL(fileURLWithPath: destination.path).standardizedFileURL
        if let (url, items) = cachedColumn {
            loader.cache(url: url, items: items)
        }
        if !model.isRecentsActive, !model.isSearchActive {
            loader.cache(url: model.currentURL, items: model.displayedItems)
        }

        let special = BrowserModel.isRecents(target) || Self.isInTrash(target)
        let ancestors: [URL]
        if special {
            ancestors = []
        } else {
            let chain = Self.chain(for: target)
            ancestors = Array(chain.dropLast())
        }
        let hidden = model.showHidden
        let order = model.sortOrder
        model.navigate(to: target, selecting: selecting, scrollTarget: scrollTarget) { [loader] in
            loader.load(ancestors: ancestors, showHidden: hidden, sortOrder: order)
        }
    }
}

// MARK: - Ancestor column

private struct AncestorColumnPane: View {
    @EnvironmentObject private var model: BrowserModel
    let snapshot: ColumnSnapshot
    let pathChildURL: URL?
    let onActivate: (FileItem) -> Void
    let onFocus: () -> Void

    @StateObject private var dropState = LocalState(false)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: ColumnLayout.spacing) {
                    ForEach(snapshot.items) { item in
                        ColumnRowView(
                            item: item,
                            isSelected: false,
                            isPathChild: pathChildURL?.path == item.url.path,
                            isRenaming: false,
                            parentURL: nil,
                            registerFrame: false,
                            onSelect: { _ in
                                onFocus()
                                onActivate(item)
                            },
                            onOpen: {
                                onFocus()
                                if item.isBrowsableFolder {
                                    onActivate(item)
                                } else {
                                    model.open(item)
                                }
                            }
                        )
                        .id(item.id)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, minHeight: 1, alignment: .top)
            }
            .onAppear { scrollToPathChild(proxy, animated: false) }
            .onChange(of: snapshot.items.count) { _, _ in
                scrollToPathChild(proxy, animated: false)
            }
            .onChange(of: pathChildURL) { _, _ in
                scrollToPathChild(proxy, animated: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(dropState.value ? Color.accentColor.opacity(0.08) : Color.clear)
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
            model.handleDrop(
                providers: providers,
                into: snapshot.url,
                copy: NSEvent.modifierFlags.contains(.option)
            )
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.primary.opacity(0.09))
                .frame(width: 1)
                .allowsHitTesting(false)
        }
    }

    private func scrollToPathChild(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let pathChildURL, snapshot.items.contains(where: { $0.id == pathChildURL }) else { return }
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeInOut(duration: 0.14)) {
                    proxy.scrollTo(pathChildURL, anchor: .center)
                }
            } else {
                proxy.scrollTo(pathChildURL, anchor: .center)
            }
        }
    }
}

// MARK: - Active column

private struct ActiveColumnPane: View {
    @ObservedObject var model: BrowserModel
    let onFocus: () -> Void
    let onOpen: (FileItem) -> Void

    @StateObject private var dropState = LocalState(false)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                if model.displayedItems.isEmpty {
                    emptyColumnPlaceholder
                        .frame(maxWidth: .infinity, minHeight: 320, alignment: .center)
                } else {
                    LazyVStack(spacing: ColumnLayout.spacing) {
                        ForEach(model.displayedItems) { item in
                            ColumnRowView(
                                item: item,
                                isSelected: model.selection.contains(item.id),
                                isPathChild: false,
                                isRenaming: model.renamingURL == item.id,
                                parentURL: model.parentURL(for: item),
                                registerFrame: true,
                                onSelect: { modifiers in
                                    onFocus()
                                    model.select(item, modifiers: modifiers)
                                },
                                onOpen: {
                                    onOpen(item)
                                }
                            )
                            .id(item.id)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 5)
                    .frame(maxWidth: .infinity, minHeight: 1, alignment: .top)
                }
            }
            .onChange(of: model.keyboardScrollTarget) { _, target in
                guard let target else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                    model.keyboardScrollTarget = nil
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(dropState.value ? Color.accentColor.opacity(0.08) : Color.clear)
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
            guard !model.isRecentsActive else { return false }
            return model.handleDrop(
                providers: providers,
                into: model.currentURL,
                copy: NSEvent.modifierFlags.contains(.option)
            )
        }
        .contextMenu {
            FileAreaContextMenu()
        }
    }

    private var emptyColumnPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: emptySymbol)
                .font(.system(size: 26, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.accentColor.opacity(0.8))
            Text(emptyTitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
    }

    private var emptySymbol: String {
        if model.isSearchActive { return model.isSearching ? "hourglass" : "magnifyingglass" }
        if model.isRecentsActive { return "clock" }
        if model.isTrashActive { return "trash" }
        return "folder"
    }

    private var emptyTitle: String {
        if model.isSearchActive {
            if model.isSearching { return "Searching…" }
            return "No results for “\(model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))”"
        }
        if model.isRecentsActive { return "No Recent Files" }
        if model.isTrashActive { return "Trash is Empty" }
        return "This folder is empty"
    }
}

// MARK: - Row

private struct ColumnRowView: View {
    @EnvironmentObject private var model: BrowserModel

    let item: FileItem
    let isSelected: Bool
    let isPathChild: Bool
    let isRenaming: Bool
    let parentURL: URL?
    let registerFrame: Bool
    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onOpen: () -> Void

    @StateObject private var hoverState = LocalState(false)
    @StateObject private var dropState = LocalState(false)

    var body: some View {
        if item.isBrowsableFolder {
            rowContent
                .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
                    model.handleDrop(
                        providers: providers,
                        into: item.url,
                        copy: NSEvent.modifierFlags.contains(.option)
                    )
                }
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        HStack(spacing: 8) {
            Image(nsImage: IconProvider.shared.icon(for: item, size: 18))
                .resizable()
                .interpolation(.high)
                .frame(width: 19, height: 19)
                .shadow(color: .black.opacity(0.12), radius: 1.5, x: 0, y: 1)

            if isRenaming {
                RenameField(
                    initialText: item.name,
                    onCommit: { newName in model.commitRename(url: item.id, newName: newName) },
                    onCancel: { model.cancelRename() }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(item.isHidden ? Color.secondary : Color.primary)
                        .lineLimit(parentURL == nil ? 1 : 2)
                        .truncationMode(.middle)
                    if let parentURL {
                        Text("in \(parentURL.lastPathComponent)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, parentURL == nil ? 4 : 3)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
        )
        .background(
            Group {
                if registerFrame {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: ItemFramesPreferenceKey.self,
                            value: [item.id: geometry.frame(in: .named(FileAreaCoordinateSpace.name))]
                        )
                    }
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if !isRenaming { onOpen() }
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                guard !isRenaming else { return }
                onSelect(NSEvent.modifierFlags)
            }
        )
        .onHover { hoverState.value = $0 }
        .contextMenu {
            FileContextMenu(item: item, parentURL: parentURL, onOpen: onOpen)
        }
    }

    private var backgroundColor: Color {
        if isSelected { return Color.accentColor.opacity(0.17) }
        if isPathChild { return Color.accentColor.opacity(0.13) }
        if dropState.value { return Color.accentColor.opacity(0.16) }
        if hoverState.value { return Color.primary.opacity(0.055) }
        return .clear
    }

    private var borderColor: Color {
        if dropState.value { return Color.accentColor.opacity(0.75) }
        if isSelected { return Color.accentColor.opacity(0.38) }
        if isPathChild { return Color.accentColor.opacity(0.28) }
        return .clear
    }

    private var borderWidth: CGFloat {
        if dropState.value { return 1.2 }
        if isSelected { return 0.8 }
        if isPathChild { return 0.7 }
        return 0
    }
}
