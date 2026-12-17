import SwiftUI

struct GoToFolderSheet: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState private var fieldFocused: Bool

    private var trimmedPath: String {
        model.goToFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    Image(systemName: "folder")
                        .font(.system(size: 20, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                }
                .frame(width: 42, height: 42)
                .folioGlass(
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous),
                    tint: Color.accentColor.opacity(0.20)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Go to Folder")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Type a path or ~, then press Return. Click a suggestion to browse deeper.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            TextField("/Users/you/Documents or ~/Desktop", text: $model.goToFolderPath)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            fieldFocused ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.12),
                            lineWidth: fieldFocused ? 1.5 : 1
                        )
                )
                .frame(width: 400)
                .focused($fieldFocused)
                .onSubmit { model.performGoToFolder() }

            if !model.goToFolderSuggestions.isEmpty {
                VStack(spacing: 1) {
                    ForEach(model.goToFolderSuggestions, id: \.self) { suggestion in
                        GoToSuggestionRow(path: suggestion) {
                            model.goToFolderPath = suggestion + "/"
                            DispatchQueue.main.async { fieldFocused = true }
                        }
                    }
                }
                .padding(4)
                .frame(width: 400)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
            }

            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") {
                    model.isShowingGoToFolder = false
                }
                .keyboardShortcut(.cancelAction)
                .folioGlassButton()

                Button("Go") {
                    model.performGoToFolder()
                }
                .keyboardShortcut(.defaultAction)
                .folioProminentButton()
                .disabled(trimmedPath.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 470)
        .onAppear {
            DispatchQueue.main.async { fieldFocused = true }
        }
    }
}

private struct GoToSuggestionRow: View {
    let path: String
    let action: () -> Void
    @StateObject private var hoverState = LocalState(false)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 12))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                Text(path)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .opacity(hoverState.value ? 1 : 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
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
