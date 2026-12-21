import AppKit
import SwiftUI

struct FileAreaView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool
    @StateObject private var marquee = MarqueeState()
    @StateObject private var frameStore = ItemFrameStore()
    @StateObject private var scrollStore = FileAreaScrollStore()

    var body: some View {
        ZStack {
            // Invisible AppKit drag source: starts a multi-file dragging session when a drag
            // begins on a selected row/cell (see FileDragSource.swift).
            FileDragSourceOverlay(model: model, framesProvider: { frameStore.frames })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)

            if model.viewMode == .column {
                ColumnView(model: model, fileAreaFocused: $fileAreaFocused)
            } else if model.displayedItems.isEmpty {
                if model.isLoadingDirectory {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    EmptyStateView()
                }
            } else if model.viewMode == .list {
                FileListView(fileAreaFocused: $fileAreaFocused, scrollStore: scrollStore)
            } else if model.viewMode == .icons {
                FileIconView(fileAreaFocused: $fileAreaFocused, scrollStore: scrollStore)
            } else {
                GalleryView(fileAreaFocused: $fileAreaFocused)
            }

            if let rect = marquee.rect {
                let visibleRect = scrollStore.viewportRect.isEmpty
                    ? rect
                    : rect.intersection(scrollStore.viewportRect)
                if !visibleRect.isNull, visibleRect.width > 0, visibleRect.height > 0 {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.accentColor.opacity(0.22),
                                    Color.accentColor.opacity(0.10),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.9), lineWidth: 1.2)
                        )
                        .shadow(color: Color.accentColor.opacity(0.18), radius: 6, x: 0, y: 2)
                        .frame(width: visibleRect.width, height: visibleRect.height)
                        .position(x: visibleRect.midX, y: visibleRect.midY)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .coordinateSpace(.named(FileAreaCoordinateSpace.name))
        .onPreferenceChange(ItemFramesPreferenceKey.self) { frames in
            frameStore.frames = frames
        }
        .simultaneousGesture(marqueeGesture)
        .task(id: marquee.isActive) {
            guard marquee.isActive else { return }
            while marquee.isActive {
                do {
                    try await Task.sleep(nanoseconds: 16_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                autoScrollDuringMarquee()
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($fileAreaFocused)
        .onKeyPress(.upArrow) {
            let modifiers = NSEvent.modifierFlags
            if modifiers.contains(.command) {
                model.goToEnclosingFolder()
            } else {
                model.moveSelection(by: -1, extending: modifiers.contains(.shift))
            }
            return .handled
        }
        .onKeyPress(.downArrow) {
            let modifiers = NSEvent.modifierFlags
            if modifiers.contains(.command) {
                model.openSelection()
            } else {
                model.moveSelection(by: 1, extending: modifiers.contains(.shift))
            }
            return .handled
        }
        .onKeyPress(.leftArrow) {
            let modifiers = NSEvent.modifierFlags
            if modifiers.contains(.command) {
                model.goBack()
                return .handled
            }
            if model.viewMode == .icons || model.viewMode == .gallery {
                model.moveSelection(by: -1, extending: modifiers.contains(.shift))
                return .handled
            }
            if model.viewMode == .column, !model.isSearchActive {
                model.goToEnclosingFolder()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.rightArrow) {
            let modifiers = NSEvent.modifierFlags
            if modifiers.contains(.command) {
                model.goForward()
                return .handled
            }
            if model.viewMode == .icons || model.viewMode == .gallery {
                model.moveSelection(by: 1, extending: modifiers.contains(.shift))
                return .handled
            }
            if model.viewMode == .column, !model.isSearchActive {
                if model.selection.count == 1,
                   let selectedID = model.selection.first,
                   let item = model.displayedItems.first(where: { $0.id == selectedID }),
                   item.isBrowsableFolder {
                    model.navigate(to: item.url)
                }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.return) {
            if !model.selection.isEmpty {
                model.beginRename()
            }
            return .handled
        }
        .onKeyPress(.space) {
            model.toggleQuickLook()
            return .handled
        }
        .onKeyPress(.escape) {
            if model.isSearchActive {
                model.searchQuery = ""
            } else {
                model.clearSelection()
            }
            return .handled
        }
        .onKeyPress(phases: .down) { press in
            let modifiers = press.modifiers
            if modifiers.contains(.command) {
                if press.characters.lowercased() == "a" {
                    model.selectAll()
                    return .handled
                }
                return .ignored
            }
            if modifiers.contains(.control) || modifiers.contains(.option) {
                return .ignored
            }
            let characters = press.characters
            guard !characters.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .ignored
            }
            let typeable = characters.unicodeScalars.allSatisfy { scalar in
                !CharacterSet.controlCharacters.contains(scalar) && !(scalar.value >= 0xF700 && scalar.value <= 0xF8FF)
            }
            guard typeable else { return .ignored }
            model.typeSelect(characters)
            return .handled
        }
    }

    // MARK: - Rubber-band (marquee) selection

    private var marqueeGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(FileAreaCoordinateSpace.name))
            .onChanged { value in
                handleMarqueeChanged(value)
            }
            .onEnded { value in
                handleMarqueeEnded(value)
            }
    }

    private func handleMarqueeChanged(_ value: DragGesture.Value) {
        // Gallery view is driven by the preview, inspector and bottom thumbnail strip instead.
        guard model.viewMode != .gallery else { return }
        if marquee.startPoint == nil {
            let start = value.startLocation
            // A drag that starts on a file row or icon cell belongs to that item (drag & drop,
            // tap gestures), not to rubber-band selection.
            let startedOnItem = frameStore.frames.values.contains { frame in
                frame.insetBy(dx: -1, dy: -1).contains(start)
            }
            if startedOnItem { return }

            marquee.startPoint = start
            marquee.lastLocation = value.location
            let modifiers = NSEvent.modifierFlags
            marquee.additive = modifiers.contains(.command) || modifiers.contains(.shift)
            marquee.baseSelection = marquee.additive ? model.selection : []
            marquee.carriedSelection = marquee.baseSelection
            marquee.isActive = true
        }

        guard marquee.isActive, let startPoint = marquee.startPoint else { return }
        marquee.lastLocation = value.location
        let rect = Self.marqueeRect(from: startPoint, to: value.location)
        if marquee.rect != rect {
            marquee.rect = rect
        }
        applyMarqueeSelection(in: rect)
    }

    private func handleMarqueeEnded(_ value: DragGesture.Value) {
        if marquee.isActive, let startPoint = marquee.startPoint {
            let rect = Self.marqueeRect(from: startPoint, to: value.location)
            applyMarqueeSelection(in: rect)
        }
        marquee.reset()
        fileAreaFocused = true
    }

    private func applyMarqueeSelection(in rect: CGRect) {
        let frames = frameStore.frames
        let visibleURLs = Set(frames.keys)
        let hits = frames.filter { $0.value.intersects(rect) }.map(\.key)
        // Items that scrolled out of the lazy viewport keep their selection while the drag continues.
        let carried = marquee.carriedSelection.subtracting(visibleURLs)
        let newSelection = marquee.baseSelection.union(carried).union(hits)
        marquee.carriedSelection = newSelection
        guard newSelection != model.selection else { return }
        // Anchor to the first selected item in display order so keyboard navigation continues from there.
        let anchor = model.displayedItems.first(where: { newSelection.contains($0.id) })?.id
        model.applyMarqueeSelection(newSelection, anchor: anchor)
    }

    /// Scrolls the active list/icon scroll view while the pointer sits near the top or bottom edge
    /// of the viewport, keeping the marquee anchored to the scrolled content.
    private func autoScrollDuringMarquee() {
        guard marquee.isActive,
              let startPoint = marquee.startPoint,
              let location = marquee.lastLocation,
              let scrollView = scrollStore.scrollView,
              scrollView.window != nil,
              let documentView = scrollView.documentView else { return }
        let viewport = scrollStore.viewportRect
        guard viewport.height > 0 else { return }

        let edgeZone: CGFloat = 36
        let maxStep: CGFloat = 20
        let contentMove: CGFloat
        if location.y < viewport.minY + edgeZone {
            let depth = min(edgeZone, viewport.minY + edgeZone - location.y)
            let intensity = max(0.12, depth / edgeZone)
            contentMove = -maxStep * intensity
        } else if location.y > viewport.maxY - edgeZone {
            let depth = min(edgeZone, location.y - (viewport.maxY - edgeZone))
            let intensity = max(0.12, depth / edgeZone)
            contentMove = maxStep * intensity
        } else {
            return
        }

        let clipView = scrollView.contentView
        let current = clipView.bounds.origin
        let maxOriginY = max(0, documentView.frame.height - clipView.bounds.height)
        let flipped = documentView.isFlipped
        var newOrigin = current
        newOrigin.y += flipped ? contentMove : -contentMove
        newOrigin.y = max(0, min(maxOriginY, newOrigin.y))
        let appliedMove = flipped ? (newOrigin.y - current.y) : (current.y - newOrigin.y)
        guard abs(appliedMove) > 0.01 else { return }

        clipView.scroll(to: newOrigin)
        scrollView.reflectScrolledClipView(clipView)

        // Move the anchor in viewport coordinates so the marquee covers the content it started on.
        let adjustedStart = CGPoint(x: startPoint.x, y: startPoint.y - appliedMove)
        marquee.startPoint = adjustedStart
        let rect = Self.marqueeRect(from: adjustedStart, to: location)
        if marquee.rect != rect {
            marquee.rect = rect
        }
        applyMarqueeSelection(in: rect)
    }

    private static func marqueeRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }
}
