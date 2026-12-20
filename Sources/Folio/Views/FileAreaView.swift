import AppKit
import SwiftUI

struct FileAreaView: View {
    @EnvironmentObject private var model: BrowserModel
    @FocusState.Binding var fileAreaFocused: Bool
    @StateObject private var marquee = MarqueeState()
    @StateObject private var frameStore = ItemFrameStore()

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
                FileListView(fileAreaFocused: $fileAreaFocused)
            } else {
                FileIconView(fileAreaFocused: $fileAreaFocused)
            }

            if let rect = marquee.rect {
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
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .coordinateSpace(.named(FileAreaCoordinateSpace.name))
        .onPreferenceChange(ItemFramesPreferenceKey.self) { frames in
            frameStore.frames = frames
        }
        .simultaneousGesture(marqueeGesture)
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
            if model.viewMode == .icons {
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
            if model.viewMode == .icons {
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
        if marquee.startPoint == nil {
            let start = value.startLocation
            // A drag that starts on a file row or icon cell belongs to that item (drag & drop,
            // tap gestures), not to rubber-band selection.
            let startedOnItem = frameStore.frames.values.contains { frame in
                frame.insetBy(dx: -1, dy: -1).contains(start)
            }
            if startedOnItem { return }

            marquee.startPoint = start
            marquee.isActive = true
            let modifiers = NSEvent.modifierFlags
            marquee.additive = modifiers.contains(.command) || modifiers.contains(.shift)
            marquee.baseSelection = marquee.additive ? model.selection : []
        }

        guard marquee.isActive, let startPoint = marquee.startPoint else { return }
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
        let hits = frameStore.frames.filter { $0.value.intersects(rect) }.map(\.key)
        let newSelection = marquee.baseSelection.union(hits)
        guard newSelection != model.selection else { return }
        // Anchor to the first selected item in display order so keyboard navigation continues from there.
        let anchor = model.displayedItems.first(where: { newSelection.contains($0.id) })?.id
        model.applyMarqueeSelection(newSelection, anchor: anchor)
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
