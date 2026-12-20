import AppKit
import SwiftUI

struct SidebarLocation: Identifiable, Hashable {
    let id: String
    let title: String
    let url: URL
    let symbol: String
    var isEjectable: Bool = false
}

struct SidebarView: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        List {
            Section("Favorites") {
                ForEach(favorites) { location in
                    SidebarRow(location: location, isSelected: isCurrent(location)) {
                        model.navigate(to: location.url)
                    }
                }
            }

            if !locations.isEmpty {
                Section("Locations") {
                    ForEach(locations) { location in
                        SidebarRow(location: location, isSelected: isCurrent(location)) {
                            model.navigate(to: location.url)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 185, idealWidth: 220, maxWidth: 270)
        .contextMenu {
            SidebarBackgroundContextMenu()
        }
    }

    private func isCurrent(_ location: SidebarLocation) -> Bool {
        if location.id == "icloud" {
            return model.isInICloudDrive
        }
        return model.currentURL.path == location.url.standardizedFileURL.path
    }

    private var favorites: [SidebarLocation] {
        let fileManager = FileManager.default
        let home = URL(fileURLWithPath: fileManager.homeDirectoryForCurrentUser.path).standardizedFileURL
        var list: [SidebarLocation] = [
            SidebarLocation(id: "recents", title: "Recents", url: BrowserModel.recentsURL, symbol: "clock"),
            SidebarLocation(id: "home", title: "Home", url: home, symbol: "house"),
        ]

        // Only probe iCloud Drive once Full Disk Access is granted: touching the iCloud folder
        // before that triggers a macOS per-folder permission prompt at launch.
        if model.hasFullDiskAccess {
            let iCloudURL = BrowserModel.iCloudDriveRootURL
            if fileManager.fileExists(atPath: iCloudURL.path) {
                list.append(
                    SidebarLocation(id: "icloud", title: "iCloud Drive", url: iCloudURL, symbol: "icloud")
                )
            }
        }

        // macOS protects Desktop, Documents and Downloads behind TCC, and merely checking whether
        // they exist would pop up the system permission dialogs. These folders always exist on a
        // standard Mac, so list them without touching them; opening one will prompt only if Full
        // Disk Access hasn't been granted.
        let protectedFolders: [(String, String, String)] = [
            ("Desktop", "Desktop", "desktopcomputer"),
            ("Documents", "Documents", "doc"),
            ("Downloads", "Downloads", "arrow.down.circle"),
        ]
        for (name, title, symbol) in protectedFolders {
            let url = home.appendingPathComponent(name, isDirectory: true)
            list.append(SidebarLocation(id: name, title: title, url: url.standardizedFileURL, symbol: symbol))
        }

        // Applications lives at /Applications, not ~/Applications (which only holds per-user apps).
        let applicationsURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if fileManager.fileExists(atPath: applicationsURL.path) {
            list.append(
                SidebarLocation(
                    id: "Applications",
                    title: "Applications",
                    url: applicationsURL.standardizedFileURL,
                    symbol: "square.grid.3x3.fill"
                )
            )
        }

        // These locations aren't TCC-protected, so a plain existence check is safe.
        let candidates: [(String, String, String)] = [
            ("Pictures", "Pictures", "photo"),
            ("Music", "Music", "music.note"),
            ("Movies", "Movies", "film"),
        ]
        for (name, title, symbol) in candidates {
            let url = home.appendingPathComponent(name, isDirectory: true)
            if fileManager.fileExists(atPath: url.path) {
                list.append(SidebarLocation(id: name, title: title, url: url.standardizedFileURL, symbol: symbol))
            }
        }
        return list
    }

    private var locations: [SidebarLocation] {
        let fileManager = FileManager.default
        let root = URL(fileURLWithPath: "/")
        let rootName = (try? root.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
        var list: [SidebarLocation] = [
            SidebarLocation(id: "root", title: rootName, url: root, symbol: "internaldrive")
        ]

        let volumesURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        let keys: [URLResourceKey] = [.volumeNameKey, .isDirectoryKey, .volumeIsInternalKey]
        if let volumes = try? fileManager.contentsOfDirectory(at: volumesURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
            for volume in volumes {
                guard let values = try? volume.resourceValues(forKeys: Set(keys)),
                      values.isDirectory == true,
                      values.volumeIsInternal != true,
                      let name = values.volumeName,
                      name != rootName else { continue }
                list.append(
                    SidebarLocation(
                        id: "volume-\(volume.path)",
                        title: name,
                        url: URL(fileURLWithPath: volume.path).standardizedFileURL,
                        symbol: "externaldrive",
                        isEjectable: true
                    )
                )
            }
        }

        list.append(
            SidebarLocation(
                id: "trash",
                title: "Trash",
                url: BrowserModel.trashURL,
                symbol: "trash"
            )
        )
        return list
    }
}

private struct SidebarRow: View {
    @EnvironmentObject private var model: BrowserModel
    let location: SidebarLocation
    let isSelected: Bool
    let action: () -> Void
    @StateObject private var hoverState = LocalState(false)
    @StateObject private var dropState = LocalState(false)

    var body: some View {
        HStack(spacing: 2) {
            Button(action: action) {
                HStack(spacing: 9) {
                    Image(systemName: location.symbol)
                        .font(.system(size: 13.5, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.accentColor))
                        .frame(width: 19)
                    Text(location.title)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
                .padding(.leading, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if location.isEjectable {
                Button {
                    model.ejectVolume(location.url)
                } label: {
                    Image(systemName: "eject")
                        .font(.system(size: 11, weight: .semibold))
                        // 20×22 inside a 22 pt row leaves the same ~5.5 pt visual margin
                        // above, below and to the right of the glyph.
                        .frame(width: 20, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isSelected ? AnyShapeStyle(Color.white.opacity(0.92)) : AnyShapeStyle(Color.secondary))
                .help("Eject “\(location.title)”")
            }
        }
        // The row highlight wraps the edge eject button with an even right inset.
        .padding(.trailing, location.isEjectable ? 1 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(rowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(rowBorder, lineWidth: dropState.value ? 1.3 : 0)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onHover { hoverState.value = $0 }
        .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
            guard !BrowserModel.isRecents(location.url) else { return false }
            return model.handleDrop(
                providers: providers,
                into: location.url,
                copy: NSEvent.modifierFlags.contains(.option)
            )
        }
        .contextMenu {
            SidebarLocationContextMenu(location: location, open: action)
        }
        .listRowInsets(EdgeInsets(top: 1, leading: 2, bottom: 1, trailing: 2))
        .listRowSeparator(.hidden)
    }

    private var rowBackground: AnyShapeStyle {
        if isSelected {
            // Solid accent fill with no glow/gradient keeps the selection pill crisp-edged
            // like a native sidebar button in both light and dark appearances.
            return AnyShapeStyle(Color.accentColor)
        }
        if dropState.value {
            return AnyShapeStyle(Color.accentColor.opacity(0.22))
        }
        if hoverState.value {
            return AnyShapeStyle(Color.primary.opacity(0.07))
        }
        return AnyShapeStyle(Color.clear)
    }

    private var rowBorder: Color {
        if dropState.value { return Color.accentColor.opacity(0.85) }
        return Color.clear
    }
}
