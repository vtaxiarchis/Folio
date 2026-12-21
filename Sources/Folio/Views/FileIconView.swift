import AppKit
import SwiftUI
import FolioCore

struct FileIconView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool
    let scrollStore: FileAreaScrollStore
    @StateObject private var dropState = LocalState(false)

    private let columns = [GridItem(.adaptive(minimum: 108, maximum: 134), spacing: 12)]

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(model.displayedItems) { item in
                            FileIconCell(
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
                    .padding(20)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                    .background(
                        // Empty space around the grid: a click clears the selection.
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
}

struct FileIconCell: View {
    @EnvironmentObject private var model: BrowserModel
    let item: FileItem
    let isSelected: Bool
    let parentURL: URL?
    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onOpen: () -> Void

    @StateObject private var thumbnailState = LocalState<NSImage?>(nil)
    @StateObject private var hoverState = LocalState(false)
    @StateObject private var dropState = LocalState(false)

    private var isRenaming: Bool { model.renamingURL == item.id }

    var body: some View {
        if item.isBrowsableFolder {
            cellContent
                .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
                    model.handleDrop(
                        providers: providers,
                        into: item.url,
                        copy: NSEvent.modifierFlags.contains(.option)
                    )
                }
        } else {
            cellContent
        }
    }

    private var cellContent: some View {
        VStack(spacing: 6) {
            Image(nsImage: thumbnailState.value ?? IconProvider.shared.icon(for: item, size: 68))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 68, height: 68)
                .shadow(color: .black.opacity(0.16), radius: 4, x: 0, y: 2)

            if isRenaming {
                RenameField(
                    initialText: item.name,
                    onCommit: { newName in model.commitRename(url: item.id, newName: newName) },
                    onCancel: { model.cancelRename() }
                )
                .frame(width: 100)
            } else {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .foregroundStyle(item.isHidden ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
            }

            if let parentURL {
                Text(parentURL.lastPathComponent)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
        )
        .background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ItemFramesPreferenceKey.self,
                    value: [item.id: geometry.frame(in: .named(FileAreaCoordinateSpace.name))]
                )
            }
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: item.url) {
            guard !item.isBrowsableFolder else {
                thumbnailState.value = nil
                return
            }
            thumbnailState.value = await IconProvider.shared.thumbnail(for: item, size: 68)
        }
        // Double click opens; single click selects immediately via a simultaneous gesture.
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
        if dropState.value { return Color.accentColor.opacity(0.16) }
        if hoverState.value { return Color.primary.opacity(0.055) }
        return .clear
    }

    private var borderColor: Color {
        if dropState.value { return Color.accentColor.opacity(0.75) }
        if isSelected { return Color.accentColor.opacity(0.38) }
        return .clear
    }

    private var borderWidth: CGFloat {
        if dropState.value { return 1.2 }
        if isSelected { return 0.8 }
        return 0
    }
}
