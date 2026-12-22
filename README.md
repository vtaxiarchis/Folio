# Folio

[![CI](https://github.com/vtaxiarchis/Folio/actions/workflows/ci.yml/badge.svg)](https://github.com/vtaxiarchis/Folio/actions/workflows/ci.yml)

A modern, native macOS file browser — an early vertical slice of a “better Finder” built with Swift, SwiftUI and AppKit.

![Folio list view](docs/screenshot-list.png)

> **Status:** v0.1 working vertical slice. It browses the real file system with the core view, navigation and a first set of file operations. Many Finder features are still on the roadmap below.

## Screenshots

**Icon view**

![Folio icon view](docs/screenshot-icons.png)

**Column view**

![Folio column view](docs/screenshot-columns.png)

**Gallery view**

![Folio gallery view](docs/screenshot-gallery.png)

**Go panel**

![Folio Go panel](docs/screenshot-go.png)

## Features

- **Modern macOS design** — on macOS 26+ Folio uses Liquid Glass for the breadcrumb path, search field, status bar, empty-state tiles, popups and buttons (`glassEffect`, `.buttonStyle(.glass)` / `.glassProminent`); on macOS 14–15 it falls back to matching materials, gradients and shadows. Selections use tinted continuous-corner highlights with subtle borders and shadows, over a soft accent-tinted backdrop.
- **Browse the real file system** — Home, Desktop, Documents, Downloads, Applications, Pictures, Music, Movies, iCloud Drive (when present) and mounted external volumes.
- **iCloud Drive like Finder** — when iCloud Drive is present, the sidebar shows an **iCloud Drive** favorite that stays highlighted while browsing inside it. Its breadcrumb is rooted at **iCloud Drive** instead of the raw `Library/Mobile Documents/com~apple~CloudDocs` path, and the Desktop/Documents aliases inside iCloud Drive appear as normal browsable folders (even though macOS marks those symlinks hidden).
- **Complete Applications view** — the sidebar’s Applications shortcut opens `/Applications` and merges in `/System/Applications` (and their `Utilities` folders), so every installed app appears like in Finder. System apps are protected from rename/duplicate/trash and searching while in Applications includes them too.
- **Tabs & multiple windows** — native macOS window tabs and multiple windows. **New Window** (`⌘N`) opens an independent window, **New Tab** (`⌘T`) opens a tab in the active window’s tab group, the native tab bar includes the **+** button, and the system **Show Previous/Next Tab** commands (`⌃⇥` / `⌃⇧⇥`) cycle through tabs. Every tab/window has its own folder, history, selection, search and undo/redo history; shared preferences (view mode, sorting, hidden files) persist across windows.
- **List, icon, column and gallery views** (`⌘1` / `⌘2` / `⌘3` / `⌘4`) with Finder icons and Quick Look thumbnails.
- **Gallery view & Quick Look strip** — a large Quick Look preview of the selected item, a metadata inspector (kind, size, created/modified dates, location, Quick Look and Get Info actions) and a horizontal Quick Look thumbnail strip along the bottom. Arrow keys move the selection and auto-scroll the strip; click, Shift/⌘-click, double-click, Return rename, Space Quick Look, context menus and dragging selected items all work from the strip.
- **Column view** — Finder-style cascading columns from the volume root to the current folder, with the selected folder highlighted in parent columns and the active folder’s contents in the rightmost column. Click a folder or file in any ancestor column to navigate there; click a folder in the active column to append its contents as a new column; `←` goes to the enclosing folder and `→` opens a selected folder into the next column. Ancestor columns are cached for instant switching and refreshed in the background, each column scrolls independently, and you can drop files onto any column or folder row. Recents, Trash and search results show a single column.
- **Sidebar favorites & locations** — Recents, Home, iCloud Drive, Desktop, Documents, Downloads, Applications, Pictures, Music, Movies, the boot volume, mounted external drives, and **Trash** at the bottom of Locations. Clickable breadcrumb path, back/forward history, and “Enclosing Folder”.
- **Trash** — browse `~/.Trash` from the sidebar with a dedicated “Trash” title, breadcrumb, and empty state. Quick Look, Get Info, rename, copy, drag items out to restore them; drop files onto Trash in the sidebar (or into the Trash view) to move them to the Trash, with undo support. New Folder and Paste are disabled inside the Trash.
- **Adaptive breadcrumb path** — when the full path gets too wide, Folio keeps the volume/root and the trailing folders that fit and collapses the middle folders into a clickable **“…”** pill (ViewThatFits). Clicking the pill lists the hidden folders so you can jump straight to them; resizing the window progressively hides or restores folders. Drop targets and the neutral dark-glass styling stay intact.
- **Recents smart folder** — **Recents** at the top of the sidebar Favorites shows files you opened or previewed with Quick Look in Folio, newest first (up to 50, persisted across launches). Rows show their parent folder (`in Documents`), search filters the list live, missing files drop out automatically, renames/moves/trash/undo keep entries up to date, and the context menu offers **Remove from Recents**. Sidebar or background right-click → **Clear Recents** clears the list without touching files. Recents replaces the working directory in the breadcrumb (just “Recents”) and disables folder-only actions like New Folder, paste, drops and sorting.
- **Finder-style Go menu** — Back, Forward, Enclosing Folder, **Recent Folders** submenu (last 10 visited folders, persisted, with Clear Menu), Documents, Desktop, Downloads, Home, Computer, Applications, Utilities, iCloud Drive, Network, and **Go to Folder…** with all the usual shortcuts (`⇧⌘O`, `⇧⌘D`, `⌥⌘L`, `⇧⌘H`, `⇧⌘C`, `⇧⌘A`, `⇧⌘U`, `⇧⌘I`, `⇧⌘K`, `⇧⌘G`).
- **Go popover panel** — a compact location-arrow button in the toolbar (next to back/forward/up) opens a custom popover with a **Go to Folder** field and live suggestions (press Return or click a suggestion to jump), a 3-column grid of location tiles with icons (Home, Desktop, Documents, Downloads, Applications, Utilities, Computer, iCloud Drive, Network), and a Recent Folders list with one-click jump and Clear. A “Go to Folder…” link opens the full sheet.
- **Smart ⌘C / ⌘X / ⌘V / ⌘A** — when a text field is being edited (search, rename, Go to Folder, Go panel path field), these commands act on the text via the standard text responder actions; otherwise they cut/copy/paste/select files in the file area.
- **Go to Folder with live suggestions** — type an absolute path, `~`/`~/…`, or a home-relative name (`Desktop`, `Documents/Projects`); matching folders appear as you type (tilde paths stay abbreviated with `~`), click a suggestion to keep drilling down, or press Return to jump. A path to a file reveals it in its enclosing folder.
- **Eject external drives & disk images** — mounted volumes under `/Volumes` appear in the sidebar’s Locations section with an **eject** button; they also have **Eject “…”** in their right-click menu (and in the item menu when browsing `/Volumes`). Ejecting unmounts safely, shows a friendly message if the volume is busy, navigates home if you were inside it, and the Locations list refreshes automatically as volumes are mounted or ejected.
- **Sorting** by name, date modified, size or kind (ascending/descending), with “Keep folders on top”.
- **Keyboard-first navigation** — arrows, shift-click ranges, command-click toggling, type-to-search via the search field.
- **Search** — live recursive file-name search from the current folder (debounced, runs off the main thread and cancels promptly when you navigate away or change the query). Searching from **Macintosh HD** prioritizes `/Users`, `/Applications` and `/System/Applications` and skips the `/System/Volumes/Data` mirror, so user files/apps appear quickly instead of scanning the entire system library first.
- **File operations** — New Folder, inline Rename, Duplicate, Move to Trash, Copy Path, Reveal in Finder, Go to Folder.
- **Undo (`⌘Z`) & Redo (`⌘⇧Z`)** — reverses or re-applies the latest New Folder, Rename (including case-only renames), Duplicate, Move to Trash (restores from / returns to the Trash), Paste/Copy, Cut/Move, or drag-and-drop Move/Copy. The Edit menu shows the action name (`Undo Move`, `Redo Rename`, …), redo is cleared by any new file operation, and the history keeps the last 50 steps in each direction. In text fields, `⌘Z` / `⌘⇧Z` undo and redo typing instead. Failed undos/redos explain why (e.g. the item is no longer in the Trash).
- **Copy, Cut & Paste** — `⌘C` / `⌘X` / `⌘V` copy or cut selected items and paste them into another folder. `⌥⌘V` pastes as a move, and right-clicking a folder offers **Paste Into Folder**. Folio writes file URLs to the system pasteboard, so files copied in Finder can be pasted into Folio and vice versa.
- **Get Info (⌘I)** — detailed panel with icon, kind, size, path, created/modified dates, owner, group, POSIX permissions, access flags, symlink destination, and for folders a recursive size/file/folder summary computed off the main thread.
- **Open With & Open in Terminal** — context-menu **Open With ▸** submenu lists the default app and other apps that can open the item; folders can be opened directly in Terminal. Sidebar folders have the same options.
- **Select All (`⌘A`) and type-select** — select all visible items, or just start typing a file name to jump to it; repeating the same letter cycles through matching names.
- **Rubber-band (marquee) selection** — drag a selection rectangle starting in the empty space of the list or icon view to select every row/icon it touches, with a live highlight rectangle. Dragging near or past the top or bottom edge auto-scrolls the viewport and keeps selecting items as they scroll into the marquee (including items that scroll out of the lazy-loaded viewport). Hold `⌘` or `⇧` while starting the drag to add to the current selection. Dragging that starts on an item still drags that item instead. Clicking empty space clears the selection.
- **Right-click context menus throughout the interface** — files/folders (Open, Open With ▸, Open in Terminal, Quick Look, Get Info, Cut, Copy, Paste Into Folder, Rename, Duplicate, Copy Path, Show in Enclosing Folder, Reveal in Finder, Move to Trash), empty space in list/icon views and empty folders (New Folder, Paste, Move Items Here, Sort By, View, Refresh, Copy Folder Path, Reveal in Finder, Enable Full Disk Access), sidebar locations (Open, Open in Terminal, Get Info, Paste Into Folder, Copy Path, Reveal in Finder), sidebar background (Go to Home, Go to Folder…, Refresh), breadcrumb folders (Open, Enclosing Folder, Copy Path, Reveal in Finder) and the status bar (Copy Folder Path, Refresh, Show Hidden Files).
- **Drag & drop** — drag files/folders out to other apps; drop files onto a folder row/cell, any folder in the breadcrumb path above (so you can drag items up to an ancestor folder), any sidebar location, or the blank file-area/window background to move them there. **Multi-selection drag:** when several items are selected, dragging any one of them drags the whole selection together (a native AppKit dragging session with one file URL per selected item). Hold **Option** while dropping to copy instead of move. The drop target highlights while hovering. On name collisions Folio asks **Replace / Keep Both / Skip** (Keep Both appends a counter like ` 2`).
- **Conflict resolution, operation progress & cancel** — copying, moving, pasting, dropping, duplicating and moving to Trash run off the main thread with a floating progress card (current file name, percentage bar, bytes copied and item count) that appears for operations lasting more than a moment. A **Cancel** button stops the operation, removes any partially copied item, and keeps already completed items undoable. Name collisions show a **Replace / Keep Both / Skip** dialog with an **Apply this choice to all remaining conflicts** checkbox. Folder copies use `copyfile` with cumulative byte progress while preserving metadata, xattrs, ACLs and symlinks; cross-volume moves copy with progress and then remove the source.
- **Quick Look** — press Space on selected items to preview them with the system Quick Look panel (`⌘Y` also works).
- **Live updates** — the current directory is watched, so changes made elsewhere appear automatically.
- **Hidden files toggle** (`⇧⌘.`), persisted view mode, sort order and last visited folder.
- **One-time Full Disk Access popup** — explains the permission, opens System Settings straight to the Full Disk Access pane, detects when access is granted (without a restart), dismisses itself and reloads; after that Folio can browse every folder without per-folder macOS prompts. See [Permissions](#permissions--full-disk-access).
- **Status bar disk usage** — alongside the item/selection summary and Full Disk Access status pill, the status bar shows the current volume (disk icon + name), a compact usage bar filled from the left with used space and free space remaining on the right (green, turning yellow below 20% free and red below 10% free) plus the free-space amount, with a tooltip showing used, free and total capacity.
- **Error handling** — friendly alerts for permissions, missing files, invalid names and name collisions.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| New Window | `⌘N` |
| New Tab | `⌘T` |
| Show Previous / Next Tab | `⌃⇥` / `⌃⇧⇥` |
| Back / Forward | `⌘[` / `⌘]` |
| Enclosing folder | `⌘↑` |
| Open selection | `⌘O` or `⌘↓` (or double-click) |
| Quick Look | `Space` or `⌘Y` |
| Get Info | `⌘I` |
| Rename | `Return` |
| New Folder | `⇧⌘N` |
| Duplicate | `⌘D` |
| Cut / Copy / Paste | `⌘X` / `⌘C` / `⌘V` |
| Move Items Here (paste as move) | `⌥⌘V` |
| Copy Path | `⌥⌘C` |
| Reveal in Finder | `⇧⌘R` |
| Move to Trash | `⌘⌫` |
| Undo last file operation / text edit | `⌘Z` |
| Redo last file operation / text edit | `⌘⇧Z` |
| Select All | `⌘A` |
| Type-select | Type a name; repeat a letter to cycle matches |
| Go to Folder… | `⇧⌘G` |
| Go menu: Documents / Desktop / Downloads | `⇧⌘O` / `⇧⌘D` / `⌥⌘L` |
| Go menu: Home / Computer / Applications | `⇧⌘H` / `⇧⌘C` / `⇧⌘A` |
| Go menu: Utilities / iCloud Drive / Network | `⇧⌘U` / `⇧⌘I` / `⇧⌘K` |
| as List / as Icons / as Columns / as Gallery | `⌘1` / `⌘2` / `⌘3` / `⌘4` |
| Show Hidden Files | `⇧⌘.` |
| Search | `⌘F` |
| Refresh | `⌘R` |
| Move selection | Arrow keys (add `Shift` to extend) |
| Clear search / deselect | `Esc` |

## Build and run

Requirements: macOS 14+, Swift 6 toolchain (the Command Line Tools are enough — a full Xcode install is not required).

```bash
./scripts/build-app.sh release     # builds build/Folio.app
open build/Folio.app
```

For a faster debug build: `./scripts/build-app.sh debug`. Running the raw binary via `swift run Folio` is not recommended because the app needs its bundle (`Info.plist`, icon) to behave like a regular foreground app.

### Tests / checks

The Command Line Tools toolchain doesn’t ship the XCTest or Swift Testing macro plugins, so the core checks are a small executable test runner:

```bash
swift run FolioCoreTests
```

It covers listing/sorting, recursive search, rename (including case-only renames and collision errors), unique folder/copy naming, move/copy transfers with collisions, total-byte calculation and progress-aware recursive copying, moving a folder into itself, and the Full Disk Access probe (readable, missing and permission-denied paths).

## Permissions / Full Disk Access

![Folio permission popup](docs/screenshot-permission.png)

macOS does not let an app show a single system prompt that grants access to every folder — protected locations (Desktop, Documents, Downloads, iCloud Drive, external drives, `~/Library` data and so on) require **Full Disk Access** toggled by the user in System Settings. Folio makes that a one-time flow:

1. On first launch without Full Disk Access, Folio shows a **permission popup** (sheet) explaining why it needs access and what it unlocks.
2. **Open System Settings…** takes you directly to Privacy & Security → Full Disk Access. **Reveal Folio** shows the app bundle in Finder if you need to add it with `+`, and **Restart Folio** relaunches the app if macOS hasn’t applied the change yet.
3. While the popup is open, Folio polls (and also re-checks whenever the app becomes active). As soon as Full Disk Access is detected, the popup shows a success state, dismisses itself, reloads the current folder, and the sidebar gains iCloud Drive.
4. The request is stored (`folio.hasPromptedFullDiskAccess`) so the popup only appears **once**. If you choose **Not Now**, the status bar shows **Enable Full Disk Access…** and the app menu (Folio → Full Disk Access…) lets you reopen the popup at any time.

Until Full Disk Access is granted, the status bar shows the **Enable Full Disk Access…** action pill. Once granted, it switches to a green **Full Disk Access On** status pill (clicking it opens the granted confirmation sheet). The popup itself is `Sources/Folio/Views/PermissionSheet.swift`; detection is `FullDiskAccess` in `Sources/FolioCore/FullDiskAccess.swift`, which probes TCC-protected paths (such as `/Library/Application Support/com.apple.TCC/TCC.db`) without showing any system prompts.

The sidebar intentionally avoids probing Desktop, Documents, Downloads and iCloud Drive before Full Disk Access is granted, so launching Folio only shows the in-app popup instead of a stack of macOS per-folder prompts. If you continue without granting access, opening one of those folders triggers the usual per-folder macOS prompt as a fallback.

To reset Folio’s saved view state, last folder and “already asked” flag:

```bash
defaults delete dev.folio.Folio
```

> **Note on code signing:** Folio is ad-hoc signed with a stable designated requirement (`identifier "dev.folio.Folio"`), so a Full Disk Access grant survives rebuilds once granted. Builds created before this requirement was added could have a cdhash-only TCC grant; if Full Disk Access stops applying, toggle Folio off and on once in System Settings → Privacy & Security → Full Disk Access and relaunch. Distribution builds should use a Developer ID certificate and notarization.

## Project layout

```
Sources/
  FolioCore/            Pure Foundation, no UI — reusable and testable
    FileItem.swift         FileItem, SearchHit, SortField, FileSortOrder
    FileSystemService.swift Listing, search, rename, duplicate, trash, transfer, unique naming
    FullDiskAccess.swift   Prompt-free Full Disk Access detection via TCC-protected probe paths
  Folio/                SwiftUI + AppKit app
    FolioApp.swift      @main app, AppDelegate, window scene
    Models/BrowserModel.swift  ObservableObject driving navigation, selection, search, operations, permissions
    Services/DirectoryWatcher.swift   DispatchSource-based folder watching
    Services/QuickLookCoordinator.swift  QLPreviewPanel data source/delegate
    Views/                 ContentView, sidebar, toolbar, breadcrumb, list/icon/column/gallery views, permission popup, menus
    Utilities/             IconProvider (icons + QL thumbnails), formatters, LocalState
Tests/FolioCoreTests/   Executable checks for FolioCore
Resources/Info.plist       App bundle metadata
Resources/AppIcon.icns     Generated icon
scripts/build-app.sh       Builds and assembles build/Folio.app
scripts/make-icon.swift    Renders the icon with CoreGraphics; make-icon.sh wraps iconutil
```

### Implementation notes

- **Core/UI split:** `FolioCore` is stateless, `Sendable` and covered by checks. `BrowserModel` is `@MainActor` and owns navigation history, sorting, selection anchors, debounced search, drag & drop and error mapping.
- **Command Line Tools quirk:** SwiftUI’s `@State` is a macro whose plugin ships only with full Xcode. To keep the project buildable with just the Command Line Tools, the app avoids `@State`/`@Entry`/`@Animatable` and uses `@StateObject`, `@ObservedObject`, `@EnvironmentObject`, `@FocusState` plus a tiny `LocalState` observable box. With full Xcode installed you could switch those back to `@State` if preferred.
- **URL normalization:** directory URLs are normalized to `file:///path` (no trailing slash) so selection IDs compare reliably across `contentsOfDirectory`, watcher reloads and search results.
- **Click responsiveness:** rows use a simultaneous single-tap gesture for selection and a separate double-tap gesture to open, so single-click selection happens immediately instead of waiting for the double-click timeout.
- **Performance:** directory listings, navigation loads, watcher reloads, sorting and Go to Folder suggestions run off the main thread with generation-based cancellation (stale results are discarded, so rapid navigation never blocks or flashes wrong contents). Column view ancestor listings load asynchronously too. Finder icons are cached by UTType for regular files/folders (path-cached only for packages/symlinks), Quick Look thumbnails are limited to 4 concurrent cancellable requests, and row frame tracking for drag/marquee selection is kept outside SwiftUI state so scrolling doesn’t re-render the whole file area.

## Known limitations & roadmap

- No split panes yet (tabs and multiple windows are supported).
- Dropping a multi-selection that mixes movable items with read-only system items can partially complete before reporting an error.
- Undo/redo history is in-memory for the current session (up to 50 operations each way).
- Search is a recursive name match, not Spotlight-backed content search; results are capped at 300. Root searches focus on user folders and applications to stay fast.
- Categories/tags and custom sidebar editing are not implemented yet.
- Not sandboxed or notarized; intended for local use.

## License

[MIT](LICENSE) © 2026 Vaios Taxiarchis

## Name

Working name: **Folio**. Do a trademark/App Store check before distributing publicly.

**App icon:** staggered paper files emerging from a brighter slate folio pocket on a white rounded-square plate with a soft cool gradient (`docs/icon.png`). The full 10-size `.icns` is generated by `scripts/make-icon.swift` via `scripts/make-icon.sh`.
