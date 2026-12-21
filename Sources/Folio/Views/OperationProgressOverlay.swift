import SwiftUI

/// Tracks the delayed appearance of the operation progress card.
@MainActor
private final class ProgressOverlayVisibility: ObservableObject {
    @Published var visible = false
    private var currentID: UUID?
    private var showWorkItem: DispatchWorkItem?

    func prepare(id: UUID) {
        guard currentID != id else { return }
        currentID = id
        visible = false
        showWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.18)) {
                self?.visible = true
            }
        }
        showWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    func cancel() {
        showWorkItem?.cancel()
        showWorkItem = nil
        currentID = nil
        visible = false
    }
}

/// Floating progress card shown while a long copy, move, duplicate or trash operation is running.
/// It appears only after a short delay so quick operations never flash a progress panel.
struct OperationProgressOverlay: View {
    let progress: OperationProgressState
    let onCancel: () -> Void
    @StateObject private var visibility = ProgressOverlayVisibility()

    var body: some View {
        ZStack {
            // Keep a non-empty base view so `.onAppear`/`.onChange` run even while the card is
            // hidden behind the 350 ms delay (an empty conditional Group never fires them).
            Color.clear
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            if visibility.visible {
                card
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .onAppear {
            visibility.prepare(id: progress.id)
        }
        .onChange(of: progress.id) { _, newID in
            visibility.prepare(id: newID)
        }
        .onDisappear {
            visibility.cancel()
        }
        .allowsHitTesting(visibility.visible)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 11) {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(progress.isCancelling ? "Cancelling…" : (progress.detail.isEmpty ? "Working…" : progress.detail))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if let fraction = progress.fraction {
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if let fraction = progress.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
            }

            HStack(spacing: 8) {
                if progress.usesBytes, progress.totalBytes > 0 {
                    Text("\(ByteCountFormatter.string(fromByteCount: progress.completedBytes, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: progress.totalBytes, countStyle: .file))")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if progress.totalItems > 0 {
                    Text("\(min(progress.completedItems, progress.totalItems)) of \(progress.totalItems) \(progress.totalItems == 1 ? "item" : "items")")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Button(progress.isCancelling ? "Cancelling…" : "Cancel") {
                    onCancel()
                }
                .controlSize(.small)
                .folioGlassButton()
                .disabled(progress.isCancelling)
                .help("Stop this operation and remove any partially copied item")
            }
        }
        .padding(16)
        .frame(width: 380)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.24), radius: 22, x: 0, y: 10)
        .padding(20)
    }
}
