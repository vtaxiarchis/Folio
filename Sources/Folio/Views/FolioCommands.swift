import AppKit
import SwiftUI
import FolioCore

struct FolioCommands: Commands {
    @ObservedObject var model: BrowserModel

    private var recentFolderItems: [URL] {
        model.recentFolders.filter { $0.path != model.currentURL.path }
    }

    /// True while a text field (search, rename, Go to Folder, Go panel path field, …) is being
    /// edited, in which case ⌘Z / ⌘C / ⌘X / ⌘V / ⌘A should operate on text instead of files.
    private var isEditingText: Bool {
        model.isEditingText
    }

    private func sendTextAction(_ selector: Selector) {
        NSApp.sendAction(selector, to: nil, from: nil)
    }

    private var undoMenuTitle: String {
        if isEditingText { return "Undo" }
        if let name = model.undoActionName { return "Undo \(name)" }
        return "Undo"
    }

    private var redoMenuTitle: String {
        if isEditingText { return "Redo" }
        if let name = model.redoActionName { return "Redo \(name)" }
        return "Redo"
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Full Disk Access…") { model.showPermissionPopup() }
        }

        CommandGroup(replacing: .newItem) {
            Button("New Folder") { model.newFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.isSearchActive)
            Divider()
            Button("Open") { model.openSelection() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model.selection.isEmpty)
            Button("Quick Look") { model.toggleQuickLook() }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(model.selection.isEmpty)
            Button("Get Info") { model.showInfo() }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(model.selection.isEmpty)
        }

        CommandGroup(replacing: .undoRedo) {
            Button(undoMenuTitle) {
                if isEditingText {
                    if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, let undoManager = textView.undoManager {
                        undoManager.undo()
                    } else {
                        NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                    }
                } else {
                    model.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!isEditingText && !model.canUndo)

            Button(redoMenuTitle) {
                if isEditingText {
                    if let textView = NSApp.keyWindow?.firstResponder as? NSTextView, let undoManager = textView.undoManager {
                        undoManager.redo()
                    } else {
                        NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                    }
                } else {
                    model.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!isEditingText && !model.canRedo)
        }

        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                if isEditingText {
                    sendTextAction(#selector(NSText.cut(_:)))
                } else {
                    model.cutSelection()
                }
            }
            .keyboardShortcut("x", modifiers: .command)

            Button("Copy") {
                if isEditingText {
                    sendTextAction(#selector(NSText.copy(_:)))
                } else {
                    model.copySelection()
                }
            }
            .keyboardShortcut("c", modifiers: .command)

            Button("Paste") {
                if isEditingText {
                    sendTextAction(#selector(NSText.paste(_:)))
                } else {
                    model.paste()
                }
            }
            .keyboardShortcut("v", modifiers: .command)

            Button("Move Items Here") { model.paste(move: true) }
                .keyboardShortcut("v", modifiers: [.command, .option])

            Divider()

            Button("Select All") {
                if isEditingText {
                    sendTextAction(#selector(NSText.selectAll(_:)))
                } else {
                    model.selectAll()
                }
            }
            .keyboardShortcut("a", modifiers: .command)
        }

        CommandGroup(after: .newItem) {
            Divider()
            Button("Rename") { model.beginRename() }
                .disabled(model.selection.isEmpty)
            Button("Duplicate") { model.duplicate() }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(model.selection.isEmpty)
            Button("Copy Path") { model.copyPath() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(model.selection.isEmpty)
            Button("Reveal in Finder") { model.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.selection.isEmpty)
            Divider()
            Button("Move to Trash") { model.trash() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(model.selection.isEmpty)
        }

        CommandMenu("Go") {
            Button("Back") { model.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!model.canGoBack)
            Button("Forward") { model.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!model.canGoForward)
            Button("Enclosing Folder") { model.goToEnclosingFolder() }
                .keyboardShortcut(.upArrow, modifiers: .command)

            Divider()

            Menu("Recent Folders") {
                if recentFolderItems.isEmpty {
                    Button("No Recent Folders") {}
                        .disabled(true)
                } else {
                    ForEach(recentFolderItems, id: \.self) { url in
                        Button(model.recentFolderTitle(url)) {
                            model.navigate(to: url)
                        }
                    }
                    Divider()
                    Button("Clear Menu") {
                        model.clearRecentFolders()
                    }
                }
            }

            Divider()

            Button {
                model.goToDocuments()
            } label: {
                Label("Documents", systemImage: "doc")
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])

            Button {
                model.goToDesktop()
            } label: {
                Label("Desktop", systemImage: "desktopcomputer")
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Button {
                model.goToDownloads()
            } label: {
                Label("Downloads", systemImage: "arrow.down.circle")
            }
            .keyboardShortcut("l", modifiers: [.command, .option])

            Button {
                model.goToHome()
            } label: {
                Label("Home", systemImage: "house")
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])

            Button {
                model.goToComputer()
            } label: {
                Label("Computer", systemImage: "internaldrive")
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])

            Button {
                model.goToApplications()
            } label: {
                Label("Applications", systemImage: "square.grid.3x3.fill")
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])

            Button {
                model.goToUtilities()
            } label: {
                Label("Utilities", systemImage: "wrench.and.screwdriver")
            }
            .keyboardShortcut("u", modifiers: [.command, .shift])

            Button {
                model.goToICloudDrive()
            } label: {
                Label("iCloud Drive", systemImage: "icloud")
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .disabled(!model.isICloudDriveAvailable)

            Button {
                model.goToNetwork()
            } label: {
                Label("Network", systemImage: "globe")
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(!model.isNetworkAvailable)

            Divider()

            Button("Go to Folder…") { model.requestGoToFolder() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
        }

        CommandMenu("View") {
            Button("as List") { model.viewMode = .list }
                .keyboardShortcut("1", modifiers: .command)
            Button("as Icons") { model.viewMode = .icons }
                .keyboardShortcut("2", modifiers: .command)
            Divider()
            Button("Show Hidden Files") { model.showHidden.toggle() }
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Button("Keep Folders on Top") { model.foldersOnTop.toggle() }
            Divider()
            Button("Focus Search") { model.requestSearchFocus() }
                .keyboardShortcut("f", modifiers: .command)
            Button("Refresh") { model.reloadPreservingSelection() }
                .keyboardShortcut("r", modifiers: .command)
        }
    }
}
