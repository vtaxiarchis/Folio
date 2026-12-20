import AppKit
import SwiftUI

private struct BreadcrumbItem: Identifiable {
    let title: String
    let url: URL

    var id: String { url.path }
}

private struct BreadcrumbCollapseOption: Identifiable {
    let hiddenCount: Int
    let visible: [BreadcrumbItem]
    let hidden: [BreadcrumbItem]

    var id: Int { hiddenCount }
}

struct BreadcrumbBar: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // ViewThatFits tries the full path first, then progressively collapses middle folders
        // into a “…” menu until the path fits the available width.
        ViewThatFits(in: .horizontal) {
            pathRow(items: components, hidden: [])
            ForEach(collapseOptions) { option in
                pathRow(items: option.visible, hidden: option.hidden)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        // Same 5 pt inset on every side so the first/last folder pill sits concentrically
        // inside the outer capsule, like a native toolbar button.
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        // Dark, neutral glass capsule (no accent tint) so the full path stands out clearly.
        .folioGlass(
            in: Capsule(),
            tint: Color.black.opacity(colorScheme == .dark ? 0.20 : 0.05)
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.primary.opacity(colorScheme == .dark ? 0.32 : 0.16),
                            Color.primary.opacity(0.06),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.14), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func pathRow(items: [BreadcrumbItem], hidden: [BreadcrumbItem]) -> some View {
        HStack(spacing: 3) {
            if let first = items.first {
                BreadcrumbComponentView(
                    title: first.title,
                    url: first.url,
                    isLast: isLast(first)
                )
                if !hidden.isEmpty {
                    breadcrumbChevron
                    BreadcrumbOverflowMenu(hidden: hidden)
                }
                ForEach(Array(items.dropFirst())) { item in
                    breadcrumbChevron
                    BreadcrumbComponentView(
                        title: item.title,
                        url: item.url,
                        isLast: isLast(item)
                    )
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var breadcrumbChevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color.primary.opacity(0.48))
    }

    private func isLast(_ item: BreadcrumbItem) -> Bool {
        item.id == components.last?.id
    }

    private var components: [BreadcrumbItem] {
        if model.isRecentsActive {
            return [BreadcrumbItem(title: "Recents", url: BrowserModel.recentsURL)]
        }
        if model.isTrashActive {
            return [BreadcrumbItem(title: "Trash", url: BrowserModel.trashURL)]
        }
        if model.isInICloudDrive {
            let root = BrowserModel.iCloudDriveRootURL
            let rootPath = root.path
            let currentPath = URL(fileURLWithPath: model.currentURL.path).standardizedFileURL.path
            var result = [BreadcrumbItem(title: "iCloud Drive", url: root)]
            if currentPath != rootPath, currentPath.hasPrefix(rootPath + "/") {
                let relative = currentPath.dropFirst(rootPath.count + 1)
                var accumulated = rootPath
                for part in relative.split(separator: "/").map(String.init) {
                    accumulated += "/" + part
                    result.append(
                        BreadcrumbItem(
                            title: FileManager.default.displayName(atPath: accumulated),
                            url: URL(fileURLWithPath: accumulated)
                        )
                    )
                }
            }
            return result
        }
        let path = model.currentURL.path
        let root = URL(fileURLWithPath: "/")
        if path == "/" {
            return [BreadcrumbItem(title: volumeDisplayName, url: root)]
        }
        var result = [BreadcrumbItem(title: volumeDisplayName, url: root)]
        var accumulated = ""
        for part in path.split(separator: "/").map(String.init) {
            accumulated += "/" + part
            let displayName = FileManager.default.displayName(atPath: accumulated)
            result.append(BreadcrumbItem(title: displayName, url: URL(fileURLWithPath: accumulated)))
        }
        return result
    }

    /// Progressively hides middle components (after the volume, before the trailing folders),
    /// keeping the root and as much of the end of the path as fits.
    private var collapseOptions: [BreadcrumbCollapseOption] {
        let all = components
        guard all.count > 2 else { return [] }
        return (1...(all.count - 2)).map { hiddenCount in
            let hidden = Array(all[1...hiddenCount])
            let suffix = Array(all[(hiddenCount + 1)...])
            return BreadcrumbCollapseOption(
                hiddenCount: hiddenCount,
                visible: [all[0]] + suffix,
                hidden: hidden
            )
        }
    }

    private var volumeDisplayName: String {
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
    }
}

/// “…” pill inserted where middle folders are collapsed. Clicking it lists the hidden folders.
private struct BreadcrumbOverflowMenu: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.colorScheme) private var colorScheme
    let hidden: [BreadcrumbItem]
    @StateObject private var hoverState = LocalState(false)

    var body: some View {
        Menu {
            ForEach(hidden) { item in
                Button {
                    model.navigate(to: item.url)
                } label: {
                    Label(item.title, systemImage: "folder")
                }
            }
        } label: {
            Text("…")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.primary.opacity(0.85))
                .frame(minWidth: 18)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            Color.primary.opacity(
                                colorScheme == .dark
                                    ? (hoverState.value ? 0.24 : 0.14)
                                    : (hoverState.value ? 0.11 : 0.06)
                            )
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.08), lineWidth: 0.75)
                )
                .contentShape(Capsule(style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hoverState.value = $0 }
        .help("Show \(hidden.count) hidden folder\(hidden.count == 1 ? "" : "s") in this path")
    }
}

/// A single clickable folder in the breadcrumb path. Every ancestor folder also accepts dropped
/// files and folders, so items can be moved up the path (hold Option while dropping to copy).
private struct BreadcrumbComponentView: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let url: URL
    let isLast: Bool
    @StateObject private var dropState = LocalState(false)
    @StateObject private var hoverState = LocalState(false)

    private var isHighlighted: Bool { isLast || dropState.value }

    var body: some View {
        Group {
            if isLast {
                componentButton
            } else {
                componentButton
                    .onDrop(of: [.fileURL, .url], isTargeted: $dropState.value) { providers in
                        model.handleDrop(
                            providers: providers,
                            into: url,
                            copy: NSEvent.modifierFlags.contains(.option)
                        )
                    }
            }
        }
    }

    private var componentButton: some View {
        Button {
            model.navigate(to: url)
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: isHighlighted ? .semibold : .medium))
                .foregroundStyle(isHighlighted ? Color.primary : Color.primary.opacity(0.82))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(backgroundStyle)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(borderColor, lineWidth: dropState.value ? 1.2 : 0.75)
                )
                .shadow(
                    color: shadowColor,
                    radius: isHighlighted ? 5 : 0,
                    x: 0,
                    y: isHighlighted ? 2 : 0
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isLast)
        .onHover { hovering in
            hoverState.value = hovering && !isLast
        }
        .help(isLast ? url.path : "\(url.path)\nDrop items here to move them into this folder (hold Option to copy)")
        .contextMenu {
            Button("Open") {
                model.navigate(to: url)
            }
            .disabled(isLast)

            Button("Enclosing Folder") {
                model.navigate(to: url.deletingLastPathComponent())
            }
            .disabled(url.path == "/")

            Divider()

            Button("Copy Path") {
                model.copyPath(of: url)
            }
            Button("Reveal in Finder") {
                model.revealInFinder(url: url)
            }
        }
    }

    private var backgroundStyle: AnyShapeStyle {
        if isHighlighted {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.primary.opacity(colorScheme == .dark ? 0.26 : 0.10),
                        Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.05),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        if hoverState.value {
            return AnyShapeStyle(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
        }
        return AnyShapeStyle(Color.clear)
    }

    private var borderColor: Color {
        if dropState.value { return Color.accentColor.opacity(0.85) }
        if isHighlighted {
            return Color.primary.opacity(colorScheme == .dark ? 0.30 : 0.12)
        }
        return Color.clear
    }

    private var shadowColor: Color {
        if dropState.value { return Color.accentColor.opacity(0.26) }
        if isHighlighted {
            return Color.black.opacity(colorScheme == .dark ? 0.34 : 0.12)
        }
        return Color.clear
    }
}
