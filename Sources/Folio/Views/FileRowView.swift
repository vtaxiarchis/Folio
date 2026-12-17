import AppKit
import SwiftUI
import FolioCore

struct FileRowView: View {
    @EnvironmentObject private var model: BrowserModel
    let item: FileItem
    let isSelected: Bool
    let parentURL: URL?
    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onOpen: () -> Void

    @StateObject private var hoverState = LocalState(false)
    @StateObject private var dropState = LocalState(false)

    private var isRenaming: Bool { model.renamingURL == item.id }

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
        HStack(spacing: FileListLayout.spacing) {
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
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(item.isHidden ? Color.secondary : Color.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .layoutPriority(1)
                        if let parentURL {
                            Text("in \(parentURL.lastPathComponent)")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(FileFormat.date(item.modificationDate))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: FileListLayout.dateColumn, alignment: .leading)

            Text(FileFormat.size(item))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: FileListLayout.sizeColumn, alignment: .trailing)

            Text(item.kind)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: FileListLayout.kindColumn, alignment: .leading)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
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
        .contentShape(Rectangle())
        // Double click opens; a simultaneous single-tap gesture selects immediately. Chaining
        // onTapGesture(count: 2) followed by onTapGesture(count: 1) makes the single click wait
        // for the double-click timeout, which feels sluggish, so the single tap is attached as a
        // simultaneous gesture instead.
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
