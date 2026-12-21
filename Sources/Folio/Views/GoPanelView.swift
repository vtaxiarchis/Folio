import SwiftUI

/// Custom popover opened by the toolbar's Go button: a Go to Folder field with live suggestions,
/// quick location tiles and a recent-folders list.
struct GoPanelView: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var pathFieldFocused: Bool

    private var recentURLs: [URL] {
        model.recentFolders.filter { $0.path != model.currentURL.path }
    }

    private var suggestions: [String] {
        Array(model.goToFolderSuggestions.prefix(4))
    }

    var body: some View {
        panelContent
            .onAppear {
                DispatchQueue.main.async { pathFieldFocused = true }
            }
    }

    @ViewBuilder
    private var panelContent: some View {
        let content = VStack(alignment: .leading, spacing: 14) {
            header
            goToFolderField

            if suggestions.isEmpty {
                quickLocations
                recentFoldersSection
            } else {
                suggestionsList
            }
        }
        .padding(16)
        .frame(width: 378)

        if colorScheme == .dark {
            // The system popover material renders as a washed-out mid-grey in
            // dark mode. Use an explicit dark surface so the panel stays dark
            // and matches the rest of the window.
            content
                .background(GoPanelDarkSurface())
                .presentationBackground { GoPanelDarkSurface() }
        } else {
            content
        }
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                Image(systemName: "location")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 34, height: 34)
            .folioGlass(
                in: RoundedRectangle(cornerRadius: 10, style: .continuous),
                tint: Color.accentColor.opacity(0.20)
            )

            VStack(alignment: .leading, spacing: 1) {
                Text("Go")
                    .font(.system(size: 15, weight: .semibold))
                Text("Jump to a recent folder, location or path.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button("Go to Folder…") {
                model.openGoToFolderSheetFromPanel()
            }
            .buttonStyle(.link)
            .font(.system(size: 11))
            .help("Open the full Go to Folder window (⇧⌘G)")
        }
    }

    private var goToFolderField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(pathFieldFocused ? Color.accentColor : Color.secondary)

            TextField("Go to Folder — path, ~, or folder name", text: $model.goToFolderPath)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($pathFieldFocused)
                .onSubmit { model.goFromPanelToTypedPath() }

            if !model.goToFolderPath.isEmpty {
                Button {
                    model.goToFolderPath = ""
                    DispatchQueue.main.async { pathFieldFocused = true }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .help("Clear path")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    pathFieldFocused ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.10),
                    lineWidth: pathFieldFocused ? 1.4 : 0.9
                )
        )
    }

    private var suggestionsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Matching Folders")
            VStack(spacing: 1) {
                ForEach(suggestions, id: \.self) { suggestion in
                    GoPanelRow(title: suggestion, subtitle: nil, symbol: "folder") {
                        model.goFromPanel(toFolderPath: suggestion)
                    }
                }
            }
        }
    }

    private var quickLocations: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Locations")
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                ],
                spacing: 8
            ) {
                GoLocationTile(title: "Home", symbol: "house") {
                    model.goFromPanel { model.goToHome() }
                }
                GoLocationTile(title: "Desktop", symbol: "desktopcomputer") {
                    model.goFromPanel { model.goToDesktop() }
                }
                GoLocationTile(title: "Documents", symbol: "doc") {
                    model.goFromPanel { model.goToDocuments() }
                }
                GoLocationTile(title: "Downloads", symbol: "arrow.down.circle") {
                    model.goFromPanel { model.goToDownloads() }
                }
                GoLocationTile(title: "Applications", symbol: "square.grid.3x3.fill") {
                    model.goFromPanel { model.goToApplications() }
                }
                GoLocationTile(title: "Utilities", symbol: "wrench.and.screwdriver") {
                    model.goFromPanel { model.goToUtilities() }
                }
                GoLocationTile(title: "Computer", symbol: "internaldrive") {
                    model.goFromPanel { model.goToComputer() }
                }
                GoLocationTile(title: "iCloud Drive", symbol: "icloud", isEnabled: model.isICloudDriveAvailable) {
                    model.goFromPanel { model.goToICloudDrive() }
                }
                GoLocationTile(title: "Network", symbol: "globe", isEnabled: model.isNetworkAvailable) {
                    model.goFromPanel { model.goToNetwork() }
                }
            }
        }
    }

    private var recentFoldersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Recent Folders")
                Spacer()
                if !recentURLs.isEmpty {
                    Button("Clear") {
                        model.clearRecentFolders()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .help("Clear the recent folders list")
                }
            }

            if recentURLs.isEmpty {
                Text("No recent folders yet.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 1) {
                    ForEach(Array(recentURLs.prefix(4)), id: \.self) { url in
                        GoPanelRow(
                            title: displayName(for: url),
                            subtitle: abbreviatedPath(for: url.deletingLastPathComponent()),
                            symbol: "clock.arrow.circlepath"
                        ) {
                            model.goFromPanel { model.navigate(to: url) }
                        }
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .kerning(0.7)
    }

    private func displayName(for url: URL) -> String {
        FileManager.default.displayName(atPath: url.path)
    }

    private func abbreviatedPath(for url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + String(path.dropFirst(home.count)) }
        return path
    }
}

private struct GoLocationTile: View {
    let title: String
    let symbol: String
    var isEnabled: Bool = true
    let action: () -> Void
    @StateObject private var hoverState = LocalState(false)

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary.opacity(0.6))
                    .frame(height: 18)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hoverState.value && isEnabled ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        hoverState.value && isEnabled ? Color.accentColor.opacity(0.38) : Color.primary.opacity(0.06),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hoverState.value = $0 }
    }
}

private struct GoPanelRow: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let action: () -> Void
    @StateObject private var hoverState = LocalState(false)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .opacity(hoverState.value ? 1 : 0.4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hoverState.value ? Color.primary.opacity(0.07) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoverState.value = $0 }
    }
}

/// Dark-mode surface for the Go popover (the default popover material is too
/// light against Folio's dark window).
private struct GoPanelDarkSurface: View {
    var body: some View {
        ZStack {
            Color(nsColor: NSColor(srgbRed: 0.125, green: 0.125, blue: 0.135, alpha: 1))
            LinearGradient(
                colors: [Color.white.opacity(0.045), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}
