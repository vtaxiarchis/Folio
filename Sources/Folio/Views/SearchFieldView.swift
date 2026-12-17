import SwiftUI

struct SearchFieldView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var searchFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(searchFocused ? Color.accentColor : Color.secondary)

            TextField(model.isSearchActive ? "Searching…" : "Search", text: $model.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($searchFocused)
                .onSubmit { searchFocused = false }
                .onExitCommand {
                    model.searchQuery = ""
                    searchFocused = false
                }

            if model.isSearching {
                ProgressView()
                    .controlSize(.mini)
            } else if !model.searchQuery.isEmpty {
                Button {
                    model.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .folioGlass(in: Capsule(), interactive: true)
        .overlay(
            Capsule()
                .strokeBorder(
                    searchFocused ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.08),
                    lineWidth: searchFocused ? 1.3 : 0.75
                )
        )
        .frame(width: 225)
    }
}
