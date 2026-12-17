import SwiftUI
import FolioCore

/// Shared context menu for file rows and icon cells. Acts on the whole selection when the clicked item is selected.
struct FileContextMenu: View {
    @EnvironmentObject private var model: BrowserModel
    let item: FileItem
    let parentURL: URL?
    let onOpen: () -> Void

    var body: some View {
        let targets = model.targets(for: item)
        let cannotModify = targets.contains { !model.canModify($0) }
        let choices = model.applicationChoices(for: item)

        Button("Open") {
            if model.selection.contains(item.id) {
                model.openSelection()
            } else {
                onOpen()
            }
        }
        if !choices.isEmpty {
            Menu("Open With") {
                ForEach(choices) { choice in
                    Button(choice.isDefault ? "\(choice.name) (Default)" : choice.name) {
                        model.open(targets, withApplicationAt: choice.url)
                    }
                }
            }
        }
        if item.isBrowsableFolder {
            Button("Open in Terminal") {
                model.openInTerminal(item.url)
            }
        }
        Button("Quick Look") {
            model.toggleQuickLook(items: targets)
        }
        Button("Get Info") {
            DispatchQueue.main.async { model.showInfo(item) }
        }
        if model.isEjectableVolume(item.url) {
            Button("Eject “\(item.name)”") {
                DispatchQueue.main.async { model.ejectVolume(item.url) }
            }
        }
        Divider()
        Button("Cut") {
            DispatchQueue.main.async {
                if !model.selection.contains(item.id) { model.select(item) }
                model.cutSelection()
            }
        }
        .disabled(cannotModify)
        Button("Copy") {
            DispatchQueue.main.async {
                if !model.selection.contains(item.id) { model.select(item) }
                model.copySelection()
            }
        }
        if item.isBrowsableFolder && model.hasPasteableItems {
            Button("Paste Into Folder") {
                model.paste(into: item.url)
            }
        }
        Divider()
        Button("Rename") {
            DispatchQueue.main.async { model.beginRename(item) }
        }
        .disabled(cannotModify)
        Button("Duplicate") {
            DispatchQueue.main.async { model.duplicate(targets) }
        }
        .disabled(cannotModify)
        Button("Copy Path") {
            DispatchQueue.main.async { model.copyPath(targets) }
        }
        if parentURL != nil {
            Button("Show in Enclosing Folder") {
                DispatchQueue.main.async { model.showInEnclosingFolder(item) }
            }
        }
        Button("Reveal in Finder") {
            DispatchQueue.main.async { model.revealInFinder(targets) }
        }
        if model.isRecentsActive {
            Divider()
            Button("Remove from Recents") {
                DispatchQueue.main.async { model.removeFromRecents(targets) }
            }
        }
        Divider()
        Button("Move to Trash", role: .destructive) {
            DispatchQueue.main.async { model.trash(targets) }
        }
        .disabled(cannotModify)
    }
}
