import SwiftUI
import FolioCore

/// Context menu shown when right-clicking the empty space of a folder (below the rows in list
/// view, around the icons in icon view, or on an empty-folder placeholder).
struct FileAreaContextMenu: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        let canPaste = model.hasPasteableItems && !model.isRecentsActive && !model.isTrashActive && !model.currentURL.path.hasPrefix("/System/")

        if !model.isRecentsActive {
            Button("New Folder") {
                model.newFolder()
            }
            .disabled(!model.canCreateFolderInCurrentLocation)
        } else {
            Button("Clear Recents") {
                model.clearRecentFiles()
            }
            .disabled(!model.hasRecentFiles)
        }

        if model.isSearchActive {
            Button("Clear Search") {
                model.searchQuery = ""
            }
        }

        Divider()

        if !model.isRecentsActive {
            Button("Paste") {
                model.paste()
            }
            .disabled(!canPaste)

            Button("Move Items Here") {
                model.paste(move: true)
            }
            .disabled(!canPaste)

            Divider()

            Menu("Sort By") {
                ForEach(SortField.allCases, id: \.self) { field in
                    Button {
                        model.toggleSort(field)
                    } label: {
                        if model.sortField == field {
                            Label(
                                "\(field.title) (\(model.sortAscending ? "Ascending" : "Descending"))",
                                systemImage: model.sortAscending ? "chevron.up" : "chevron.down"
                            )
                        } else {
                            Text(field.title)
                        }
                    }
                }
                Divider()
                Toggle("Keep Folders on Top", isOn: $model.foldersOnTop)
            }
        }

        Menu("View") {
            viewModeButton(.list)
            viewModeButton(.icons)
            viewModeButton(.column)
            viewModeButton(.gallery)
            Divider()
            Toggle("Show Hidden Files", isOn: $model.showHidden)
        }

        Button("Refresh") {
            model.reloadPreservingSelection()
        }

        if !model.isRecentsActive {
            Divider()

            Button("Copy Folder Path") {
                model.copyPath(of: model.currentURL)
            }
            Button("Reveal in Finder") {
                model.revealInFinder(url: model.currentURL)
            }
        }

        if !model.hasFullDiskAccess {
            Divider()
            Button("Enable Full Disk Access…") {
                model.showPermissionPopup()
            }
        }
    }

    @ViewBuilder
    private func viewModeButton(_ mode: ViewMode) -> some View {
        Button {
            model.viewMode = mode
        } label: {
            if model.viewMode == mode {
                Label(Self.viewModeTitle(mode), systemImage: "checkmark")
            } else {
                Text(Self.viewModeTitle(mode))
            }
        }
    }

    private static func viewModeTitle(_ mode: ViewMode) -> String {
        switch mode {
        case .list: return "as List"
        case .icons: return "as Icons"
        case .column: return "as Columns"
        case .gallery: return "as Gallery"
        }
    }
}

/// Context menu for the empty background of the sidebar.
struct SidebarBackgroundContextMenu: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        Button("Go to Home") {
            model.navigate(to: FileManager.default.homeDirectoryForCurrentUser)
        }
        Button("Go to Folder…") {
            model.requestGoToFolder()
        }
        Divider()
        Button("Refresh") {
            model.reloadPreservingSelection()
        }
        Button("Reveal Folio in Finder") {
            model.revealAppInFinder()
        }
        if !model.hasFullDiskAccess {
            Divider()
            Button("Enable Full Disk Access…") {
                model.showPermissionPopup()
            }
        }
    }
}

/// Context menu for a sidebar favorite or location.
struct SidebarLocationContextMenu: View {
    @EnvironmentObject private var model: BrowserModel
    let location: SidebarLocation
    let open: () -> Void

    var body: some View {
        let isRecentsLocation = BrowserModel.isRecents(location.url)
        let isTrashLocation = BrowserModel.isTrash(location.url)
        let canPaste = model.hasPasteableItems && !isRecentsLocation && !isTrashLocation && !location.url.path.hasPrefix("/System/")

        if isRecentsLocation {
            Button("Open") {
                open()
            }
            Divider()
            Button("Clear Recents") {
                model.clearRecentFiles()
            }
            .disabled(!model.hasRecentFiles)
        } else {
            Button("Open") {
                open()
            }
            Button("Open in Terminal") {
                model.openInTerminal(location.url)
            }
            Button("Get Info") {
                let item = FileItem(url: location.url, name: location.title, isDirectory: true)
                DispatchQueue.main.async { model.showInfo(item) }
            }
            if location.isEjectable {
                Button("Eject “\(location.title)”") {
                    model.ejectVolume(location.url)
                }
            }
            Divider()
            if model.hasPasteableItems && !isTrashLocation {
                Button("Paste Into Folder") {
                    model.paste(into: location.url)
                }
                .disabled(!canPaste)
                Divider()
            }
            Button("Copy Path") {
                model.copyPath(of: location.url)
            }
            Button("Reveal in Finder") {
                model.revealInFinder(url: location.url)
            }
        }
    }
}
