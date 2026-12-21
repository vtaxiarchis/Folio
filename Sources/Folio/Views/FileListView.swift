import AppKit
import SwiftUI
import FolioCore

enum FileListLayout {
    static let spacing: CGFloat = 12
    static let dateColumn: CGFloat = 158
    static let sizeColumn: CGFloat = 78
    static let kindColumn: CGFloat = 128
    static let nameIconInset: CGFloat = 27
}

struct FileListView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool
    let scrollStore: FileAreaScrollStore
    @StateObject private var dropState = LocalState(false)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(model.displayedItems) { item in
                                FileRowView(
                                    item: item,
                                    isSelected: model.selection.contains(item.id),
                                    parentURL: model.parentURL(for: item),
                                    onSelect: { modifiers in
                                        fileAreaFocused = true
                                        model.select(item, modifiers: modifiers)
                                    },
                                    onOpen: { model.open(item) }
                                )
                                .id(item.id)
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                        .background(
                            // Empty space below the rows: a click clears the selection. Rows sit
                            // above this layer and keep their own selection gestures.
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    fileAreaFocused = true
                                    model.clearSelection()
                                }
                        )
                        .overlay(alignment: .topLeading) {
                            ScrollViewAccessor { scrollStore.scrollView = $0 }
                                .frame(width: 0, height: 0)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: model.keyboardScrollTarget) { _, target in
                        guard let target else { return }
                        withAnimation(.easeInOut(duration: 0.12)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                        DispatchQueue.main.async {
                            model.keyboardScrollTarget = nil
                        }
                    }
                }
                .onAppear {
                    scrollStore.viewportRect = geometry.frame(in: .named(FileAreaCoordinateSpace.name))
                }
                .onChange(of: geometry.frame(in: .named(FileAreaCoordinateSpace.name))) { _, frame in
                    scrollStore.viewportRect = frame
                }
            }
        }
        .background(dropState.value ? Color.accentColor.opacity(0.08) : Color.clear)
        .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
            guard !model.isRecentsActive else { return false }
            return model.handleDrop(
                providers: providers,
                into: model.currentURL,
                copy: NSEvent.modifierFlags.contains(.option)
            )
        }
        .contentShape(Rectangle())
        .contextMenu {
            FileAreaContextMenu()
        }
    }

    private var header: some View {
        HStack(spacing: FileListLayout.spacing) {
            headerCell(.name)
                .padding(.leading, FileListLayout.nameIconInset)
                .frame(maxWidth: .infinity, alignment: .leading)
            headerCell(.dateModified)
                .frame(width: FileListLayout.dateColumn, alignment: .leading)
            headerCell(.size)
                .frame(width: FileListLayout.sizeColumn, alignment: .trailing)
            headerCell(.kind)
                .frame(width: FileListLayout.kindColumn, alignment: .leading)
        }
        .padding(.horizontal, 18)
        .frame(height: 30)
        .background(Color.primary.opacity(0.028))
    }

    private func headerCell(_ field: SortField) -> some View {
        Button {
            model.toggleSort(field)
        } label: {
            HStack(spacing: 3) {
                Text(field.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(model.sortField == field ? Color.primary : Color.secondary)
                    .lineLimit(1)
                if model.sortField == field {
                    Image(systemName: model.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isRecentsActive)
        .help(model.isRecentsActive ? "Recents are ordered by most recently used" : "Sort by \(field.title)")
    }
}
