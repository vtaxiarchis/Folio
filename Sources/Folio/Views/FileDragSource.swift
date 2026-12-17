import AppKit
import SwiftUI
import UniformTypeIdentifiers
import FolioCore

/// Invisible AppKit view covering the file area. It never receives clicks itself (`hitTest`
/// returns nil); instead a local event monitor watches left-mouse drags that start on a file row
/// or icon cell and starts a native `NSDraggingSession` carrying every selected item.
final class FileDragSourceNSView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    weak var coordinator: FileDragSourceCoordinator?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        coordinator?.updateMonitor(for: window)
    }
}

@MainActor
final class FileDragSourceCoordinator: NSObject, NSDraggingSource {
    var model: BrowserModel?
    var framesProvider: (() -> [URL: CGRect])?

    private weak var view: FileDragSourceNSView?
    private var monitor: Any?
    private weak var monitoredWindow: NSWindow?

    private struct PendingDrag {
        let startPoint: CGPoint
        let itemID: URL
        let downEvent: NSEvent
    }

    private var pendingDrag: PendingDrag?

    func attach(view: FileDragSourceNSView) {
        self.view = view
    }

    func updateMonitor(for window: NSWindow?) {
        if window === monitoredWindow, monitor != nil { return }
        removeMonitor()
        monitoredWindow = window
        guard window != nil else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        monitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Event monitoring

    private func handle(_ event: NSEvent) {
        guard let view, let window = view.window, event.window === window else { return }
        // The drag-source view is flipped and matches the file area's SwiftUI coordinate space,
        // so converted points line up with the item frames collected from the rows/cells.
        let point = view.convert(event.locationInWindow, from: nil)

        switch event.type {
        case .leftMouseDown:
            let frames = framesProvider?() ?? [:]
            if let hit = frames.first(where: { $0.value.insetBy(dx: -1, dy: -1).contains(point) }) {
                pendingDrag = PendingDrag(startPoint: point, itemID: hit.key, downEvent: event)
            } else {
                pendingDrag = nil
            }

        case .leftMouseDragged:
            guard let pending = pendingDrag, let model else { return }
            let distance = hypot(point.x - pending.startPoint.x, point.y - pending.startPoint.y)
            guard distance >= 4 else { return }
            pendingDrag = nil

            // Dragging an item that is part of a multi-selection grabs the whole selection;
            // dragging an unselected item grabs just that item.
            let urls: [URL]
            if model.selection.contains(pending.itemID), model.selection.count > 1 {
                urls = model.displayedItems
                    .filter { model.selection.contains($0.id) }
                    .map(\.url)
            } else {
                urls = [pending.itemID]
            }
            guard !urls.isEmpty else { return }
            beginDragSession(urls: urls, at: point, event: event)

        case .leftMouseUp:
            pendingDrag = nil

        default:
            break
        }
    }

    private func beginDragSession(urls: [URL], at point: CGPoint, event: NSEvent) {
        guard let view else { return }
        let draggingItems = makeDraggingItems(for: urls, at: point)
        guard !draggingItems.isEmpty else { return }
        let session = view.beginDraggingSession(with: draggingItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
    }

    private func makeDraggingItems(for urls: [URL], at point: CGPoint) -> [NSDraggingItem] {
        let iconSize: CGFloat = 36
        var items: [NSDraggingItem] = []
        for (index, url) in urls.enumerated() {
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let sourceIcon = NSWorkspace.shared.icon(forFile: url.path)
            let image = (sourceIcon.copy() as? NSImage) ?? sourceIcon
            image.size = NSSize(width: iconSize, height: iconSize)
            let offset = CGFloat(index % 6) * 3
            let frame = CGRect(
                x: point.x - iconSize / 2 + offset,
                y: point.y - iconSize / 2 + offset,
                width: iconSize,
                height: iconSize
            )
            item.setDraggingFrame(frame, contents: image)
            items.append(item)
        }
        return items
    }

    // MARK: - NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Inside Folio the drop targets decide between move and copy (Option = copy); when
        // dragging out to Finder or another app, copy the files.
        context == .outsideApplication ? [.copy] : [.move, .copy]
    }
}

/// SwiftUI wrapper that installs the invisible drag-source view behind the file area.
struct FileDragSourceOverlay: NSViewRepresentable {
    let model: BrowserModel
    let framesProvider: () -> [URL: CGRect]

    func makeCoordinator() -> FileDragSourceCoordinator {
        let coordinator = FileDragSourceCoordinator()
        coordinator.model = model
        coordinator.framesProvider = framesProvider
        return coordinator
    }

    func makeNSView(context: Context) -> FileDragSourceNSView {
        let view = FileDragSourceNSView()
        view.coordinator = context.coordinator
        context.coordinator.attach(view: view)
        return view
    }

    func updateNSView(_ nsView: FileDragSourceNSView, context: Context) {
        nsView.coordinator = context.coordinator
        context.coordinator.model = model
        context.coordinator.framesProvider = framesProvider
        context.coordinator.attach(view: nsView)
        context.coordinator.updateMonitor(for: nsView.window)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FileDragSourceNSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }
}
