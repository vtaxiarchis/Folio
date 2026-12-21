import AppKit
import SwiftUI
import FolioCore

/// Finder-style gallery view: a large preview of the selected item, a metadata inspector on the
/// right and a horizontal Quick Look thumbnail strip along the bottom.
struct GalleryView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool
    @StateObject private var dropState = LocalState(false)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                previewPane
                Divider()
                GalleryInfoPane(fileAreaFocused: $fileAreaFocused)
                    .frame(width: 242)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            GalleryStripView(fileAreaFocused: $fileAreaFocused)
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
        .onAppear {
            selectFirstIfNeeded()
        }
        .onChange(of: model.displayedItems) { _, _ in
            selectFirstIfNeeded()
        }
    }

    private var previewPane: some View {
        ZStack {
            if let item = model.primarySelection {
                GalleryPreview(item: item)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 34, weight: .regular))
                        .foregroundStyle(.tertiary)
                    Text("Select an item to preview")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
        .contentShape(Rectangle())
        .onTapGesture {
            fileAreaFocused = true
        }
    }

    private func selectFirstIfNeeded() {
        guard model.viewMode == .gallery,
              model.selection.isEmpty,
              let first = model.displayedItems.first else { return }
        model.select(first)
    }
}

/// Large Quick Look preview (or large icon for folders and packages) of the primary selection.
private struct GalleryPreview: View {
    let item: FileItem
    @StateObject private var thumbnailState = LocalState<NSImage?>(nil)

    var body: some View {
        ZStack {
            if let image = thumbnailState.value {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 7)
            } else {
                Image(nsImage: IconProvider.shared.icon(for: item, size: 180))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 180, height: 180)
                    .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.url) {
            thumbnailState.value = nil
            guard !item.isBrowsableFolder else { return }
            thumbnailState.value = await IconProvider.shared.thumbnail(for: item, size: 420)
        }
    }
}

/// Right-hand metadata column for the primary selection.
private struct GalleryInfoPane: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool

    var body: some View {
        Group {
            if let item = model.primarySelection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header(for: item)
                        if model.selection.count > 1 {
                            Label("\(model.selection.count) items selected", systemImage: "checkmark.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                        metadata(for: item)
                        Spacer(minLength: 0)
                        HStack(spacing: 8) {
                            Button("Quick Look") {
                                model.toggleQuickLook(items: [item])
                            }
                            .folioGlassButton()
                            .help("Preview with Quick Look (Space)")

                            Button("Get Info") {
                                model.showInfo(item)
                            }
                            .folioGlassButton()
                            .help("Show detailed information (⌘I)")
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 26, weight: .regular))
                        .foregroundStyle(.tertiary)
                    Text("No item selected")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.primary.opacity(0.025))
    }

    private func header(for item: FileItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: IconProvider.shared.icon(for: item, size: 44))
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
                .shadow(color: .black.opacity(0.14), radius: 4, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                if model.renamingURL == item.id {
                    RenameField(
                        initialText: item.name,
                        onCommit: { newName in model.commitRename(url: item.id, newName: newName) },
                        onCancel: { model.cancelRename() }
                    )
                    .frame(maxWidth: .infinity)
                } else {
                    Text(item.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                Text(item.kind)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func metadata(for item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            infoRow("Size", item.isDirectory ? "—" : FileFormat.size(item))
            infoRow("Modified", FileFormat.date(item.modificationDate))
            infoRow("Created", FileFormat.date(item.creationDate))
            infoRow("Where", item.url.deletingLastPathComponent().path)
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .kerning(0.5)
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Horizontal Quick Look thumbnail strip across the bottom of gallery view.
private struct GalleryStripView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(model.displayedItems) { item in
                        GalleryStripCell(
                            item: item,
                            isSelected: model.selection.contains(item.id),
                            parentURL: model.parentURL(for: item),
                            onFocus: { fileAreaFocused = true }
                        )
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .onChange(of: model.keyboardScrollTarget) { _, target in
                guard let target else { return }
                withAnimation(.easeInOut(duration: 0.14)) {
                    proxy.scrollTo(target, anchor: .center)
                }
                DispatchQueue.main.async {
                    model.keyboardScrollTarget = nil
                }
            }
            .onAppear {
                if let id = model.primarySelection?.id {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
        .frame(height: 110)
        .background(Color.primary.opacity(0.025))
    }
}

private struct GalleryStripCell: View {
    @EnvironmentObject private var model: BrowserModel
    let item: FileItem
    let isSelected: Bool
    let parentURL: URL?
    let onFocus: () -> Void
    @StateObject private var thumbnailState = LocalState<NSImage?>(nil)
    @StateObject private var hoverState = LocalState(false)

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: thumbnailState.value ?? IconProvider.shared.icon(for: item, size: 44))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 56, height: 42)
                .shadow(color: .black.opacity(0.14), radius: 3, x: 0, y: 1)
            Text(item.name)
                .font(.system(size: 10.5))
                .foregroundStyle(item.isHidden ? Color.secondary : Color.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(width: 88, height: 86)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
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
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .task(id: item.url) {
            guard !item.isBrowsableFolder else {
                thumbnailState.value = nil
                return
            }
            thumbnailState.value = await IconProvider.shared.thumbnail(for: item, size: 96)
        }
        .onTapGesture(count: 2) {
            model.open(item)
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                onFocus()
                model.select(item, modifiers: NSEvent.modifierFlags)
            }
        )
        .onHover { hoverState.value = $0 }
        .contextMenu {
            FileContextMenu(item: item, parentURL: parentURL, onOpen: { model.open(item) })
        }
    }

    private var backgroundColor: Color {
        if isSelected { return Color.accentColor.opacity(0.18) }
        if hoverState.value { return Color.primary.opacity(0.055) }
        return .clear
    }

    private var borderColor: Color {
        if isSelected { return Color.accentColor.opacity(0.42) }
        return .clear
    }

    private var borderWidth: CGFloat {
        isSelected ? 0.9 : 0
    }
}
