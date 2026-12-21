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
            if let volume = model.volumeSpace {
                HStack(spacing: 6) {
                    Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(volume.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    VolumeSpaceBar(fraction: volume.freeFraction)
                        .frame(width: 58, height: 6)
                    Text(volume.freeText)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .help(volume.helpText)
            }
            if model.showHidden {
                Label("Hidden files shown", systemImage: "eye")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            // Always show the permission state: an action pill when access is missing and a
            // green status pill when Full Disk Access is granted (clicking shows the details).
            Button {
                model.showPermissionPopup()
            } label: {
                Label(
                    model.hasFullDiskAccess ? "Full Disk Access On" : "Enable Full Disk Access…",
                    systemImage: model.hasFullDiskAccess ? "checkmark.shield.fill" : "lock.open"
                )
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(permissionTint.opacity(0.14))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(permissionTint.opacity(0.28), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .foregroundStyle(permissionTint)
            .help(
                model.hasFullDiskAccess
                    ? "Full Disk Access is enabled — Folio can browse every folder without per-folder prompts"
                    : "Grant Full Disk Access so Folio can browse every folder without per-folder prompts"
            )
        }
        // The green pill is the trailing edge button; keep the same 6 pt gap above, below
        // and to its right so the inner pill is concentric with the outer capsule.
        .padding(.leading, 14)
        .padding(.trailing, 6)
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
            Divider()
            Button(model.hasFullDiskAccess ? "Full Disk Access: On…" : "Enable Full Disk Access…") {
                model.showPermissionPopup()
            }
        }
    }

    private var permissionTint: Color {
        model.hasFullDiskAccess ? .green : .accentColor
    }
}

/// Compact disk-usage bar for the volume shown in the status bar: the filled portion starts
/// on the left and shows how much space the files use, leaving the remainder as free space.
private struct VolumeSpaceBar: View {
    /// Free-space fraction (0...1) reported by the volume.
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            let freeClamped = min(1, max(0, fraction))
            let usedFraction = 1 - freeClamped
            let usedWidth = geometry.size.width * CGFloat(usedFraction)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.14))
                Capsule(style: .continuous)
                    .fill(fillColor)
                    .frame(width: usedFraction > 0 ? max(3, usedWidth) : 0)
            }
        }
        .accessibilityLabel("Disk usage")
        .accessibilityValue("\(Int(((1 - min(1, max(0, fraction))) * 100).rounded()))% used")
    }

    private var fillColor: Color {
        if fraction <= 0.10 { return .red }
        if fraction <= 0.20 { return .yellow }
        return .green
    }
}
