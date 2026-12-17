import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct EmptyStateView: View {
    @EnvironmentObject private var model: BrowserModel
    @StateObject private var dropState = LocalState(false)

    private var emptySymbol: String {
        if model.isSearchActive { return "magnifyingglass" }
        if model.isRecentsActive { return "clock" }
        if model.isTrashActive { return "trash" }
        return "folder"
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Image(systemName: emptySymbol)
                    .font(.system(size: 38, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 94, height: 94)
            .folioGlass(
                in: RoundedRectangle(cornerRadius: 26, style: .continuous),
                tint: Color.accentColor.opacity(0.22)
            )
            .padding(.bottom, 8)

            if model.isSearchActive {
                Text(model.isSearching ? "Searching…" : "No results for “\(model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))”")
                    .font(.system(size: 17, weight: .semibold))
                Text("Try a different name or clear the search.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Button {
                    model.searchQuery = ""
                } label: {
                    Label("Clear Search", systemImage: "xmark.circle")
                }
                .folioProminentButton()
                .controlSize(.large)
                .padding(.top, 8)
            } else if model.isRecentsActive {
                Text("No Recent Files")
                    .font(.system(size: 17, weight: .semibold))
                Text("Files you open or preview with Quick Look in Folio will appear here.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    model.goToHome()
                } label: {
                    Label("Go to Home", systemImage: "house")
                }
                .folioProminentButton()
                .controlSize(.large)
                .padding(.top, 8)
            } else if model.isTrashActive {
                Text("Trash is Empty")
                    .font(.system(size: 17, weight: .semibold))
                Text("Items you move to the Trash will appear here.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("This folder is empty")
                    .font(.system(size: 17, weight: .semibold))
                Text("Drag files here or press ⇧⌘N to create a new folder.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Button {
                    model.newFolder()
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                .folioProminentButton()
                .controlSize(.large)
                .padding(.top, 8)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dropState.value && !model.isRecentsActive ? Color.accentColor.opacity(0.05) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [9, 7]))
                .foregroundStyle(Color.accentColor.opacity(dropState.value && !model.isRecentsActive ? 0.55 : 0))
                .padding(24)
                .allowsHitTesting(false)
        )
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
