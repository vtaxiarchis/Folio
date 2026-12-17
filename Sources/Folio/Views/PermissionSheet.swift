import SwiftUI

/// One-time popup that walks the user through granting Full Disk Access so Folio can browse
/// every folder without per-folder macOS permission prompts.
struct PermissionSheet: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            if model.hasFullDiskAccess {
                grantedState
            } else {
                instructions
                if model.hasOpenedPermissionSettings {
                    waitingRow
                }
                actionRow
            }
        }
        .padding(26)
        .frame(width: 590)
        .onDisappear {
            model.permissionSheetDidDisappear()
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 15) {
            ZStack {
                Image(systemName: model.hasFullDiskAccess ? "checkmark.shield.fill" : "lock.shield.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(model.hasFullDiskAccess ? Color.green : Color.accentColor)
            }
            .frame(width: 56, height: 56)
            .folioGlass(
                in: RoundedRectangle(cornerRadius: 17, style: .continuous),
                tint: (model.hasFullDiskAccess ? Color.green : Color.accentColor).opacity(0.22)
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(model.hasFullDiskAccess ? "Full Disk Access is enabled" : "Let Folio access all your folders")
                    .font(.system(size: 20, weight: .semibold))
                Text(
                    model.hasFullDiskAccess
                        ? "Folio can now browse every folder on your Mac without asking again."
                        : "macOS protects folders like Desktop, Documents, Downloads, iCloud Drive and external drives. Grant Full Disk Access once and Folio can browse everything without per-folder prompts."
                )
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 11) {
            stepRow(1, "Click “Open System Settings” below.")
            stepRow(2, "Under Full Disk Access, turn on Folio. If it isn’t listed, click + and choose Folio — use “Reveal Folio” to find the app.")
            stepRow(3, "Return to Folio. Access is detected automatically.")

            Divider()
                .padding(.vertical, 2)

            Text("Apple doesn’t offer an in-app prompt that grants access to every folder, so Full Disk Access in System Settings is the one-time switch that does. Folio only asks once.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, Color.accentColor.opacity(0.78)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
            Text(text)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var waitingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(Color.accentColor)
            Text("Waiting for Full Disk Access to be turned on…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            Button("Reveal Folio") {
                model.revealAppInFinder()
            }
            .buttonStyle(.link)
            .font(.system(size: 12))
            .help("Show the Folio app in Finder so you can drag it into the Full Disk Access list")

            Button("Restart Folio") {
                model.restartApp()
            }
            .buttonStyle(.link)
            .font(.system(size: 12))
            .help("Relaunch Folio if macOS hasn’t applied the permission yet")

            Spacer(minLength: 8)

            Button("Not Now") {
                model.dismissPermissionPopup()
            }
            .keyboardShortcut(.cancelAction)
            .folioGlassButton()

            Button(model.hasOpenedPermissionSettings ? "Open System Settings Again" : "Open System Settings…") {
                model.openFullDiskAccessSettings()
            }
            .keyboardShortcut(.defaultAction)
            .folioProminentButton()
        }
    }

    private var grantedState: some View {
        HStack(spacing: 10) {
            if model.permissionJustGranted {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.green)
                Text("You’re all set — returning to your files…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !model.permissionJustGranted {
                Button("Done") {
                    model.dismissPermissionPopup()
                }
                .keyboardShortcut(.defaultAction)
                .folioProminentButton()
            }
        }
        .frame(height: 30)
    }
}
