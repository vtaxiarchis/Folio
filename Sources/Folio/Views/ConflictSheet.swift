import AppKit
import SwiftUI

/// Asks how to resolve a name collision while copying or moving items (Replace / Keep Both / Skip).
struct ConflictSheet: View {
    @EnvironmentObject private var model: BrowserModel
    let request: TransferConflictRequest

    @StateObject private var applyToAll = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: request.sourceURL.path))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 46, height: 46)
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white, Color.accentColor)
                        .offset(x: 5, y: 5)
                }
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 5) {
                    Text("“\(request.sourceName)” already exists in “\(request.folderName)”")
                        .font(.system(size: 16, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(
                        request.isMove
                            ? "Moving this item here would replace the existing item."
                            : "Copying this item here would replace the existing item."
                    )
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Replace deletes the existing item and puts this one in its place.")
                Text("Keep Both keeps the existing item and gives the new one a unique name (like “name 2”).")
                Text("Skip leaves the existing item untouched and doesn’t copy or move this one.")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )

            Toggle("Apply this choice to all remaining conflicts", isOn: $applyToAll.value)
                .toggleStyle(.checkbox)
                .font(.system(size: 12.5))

            HStack(spacing: 10) {
                Button("Skip") {
                    model.resolveConflict(.skip, applyToAll: applyToAll.value)
                }
                .keyboardShortcut(.cancelAction)
                .folioGlassButton()

                Spacer(minLength: 8)

                Button("Replace") {
                    model.resolveConflict(.replace, applyToAll: applyToAll.value)
                }
                .folioGlassButton()

                Button("Keep Both") {
                    model.resolveConflict(.keepBoth, applyToAll: applyToAll.value)
                }
                .keyboardShortcut(.defaultAction)
                .folioProminentButton()
            }
        }
        .padding(24)
        .frame(width: 500)
        .interactiveDismissDisabled()
    }
}
