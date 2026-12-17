import SwiftUI

struct StatusBarView: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        HStack(spacing: 8) {
            if model.isSearching {
                ProgressView()
                    .controlSize(.mini)
                    .tint(Color.accentColor)
            }
            Text(model.statusText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if !model.hasFullDiskAccess {
                Button {
                    model.showPermissionPopup()
                } label: {
                    Label("Enable Full Disk Access…", systemImage: "lock.open")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help("Grant Full Disk Access so Folio can browse every folder without per-folder prompts")
            }
            if model.showHidden {
                Label("Hidden files shown", systemImage: "eye")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .folioGlass(in: Capsule())
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .contextMenu {
            Button("Copy Folder Path") {
                model.copyPath(of: model.currentURL)
            }
            Button("Refresh") {
                model.reloadPreservingSelection()
            }
            Divider()
            Toggle("Show Hidden Files", isOn: $model.showHidden)
            if !model.hasFullDiskAccess {
                Divider()
                Button("Enable Full Disk Access…") {
                    model.showPermissionPopup()
                }
            }
        }
    }
}
