import AppKit
import Combine
import SwiftUI

enum FileAreaCoordinateSpace {
    static let name = "folio.fileArea"
}

/// Collects the on-screen frame of every visible file row / icon cell in the file area's
/// coordinate space so rubber-band selection can hit-test against them.
struct ItemFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [URL: CGRect] { [:] }

    static func reduce(value: inout [URL: CGRect], nextValue: () -> [URL: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Stores the latest on-screen item frames without publishing changes. Frames update on every
/// scroll/layout pass; keeping this out of SwiftUI state avoids re-rendering the whole file area
/// while scrolling — only the drag source and marquee gesture read it, on demand.
final class ItemFrameStore: ObservableObject {
    var frames: [URL: CGRect] = [:]
}

/// Mutable state for an in-progress rubber-band (marquee) selection drag.
final class MarqueeState: ObservableObject {
    /// Current selection rectangle in file-area coordinates; publishing it draws the overlay.
    @Published var rect: CGRect?
    /// Drives the auto-scroll task while a marquee drag is in progress.
    @Published var isActive = false

    var startPoint: CGPoint?
    var lastLocation: CGPoint?
    var additive = false
    var baseSelection: Set<URL> = []
    /// Items selected during this drag that have scrolled out of the lazy-loaded viewport.
    var carriedSelection: Set<URL> = []

    func reset() {
        rect = nil
        startPoint = nil
        lastLocation = nil
        isActive = false
        additive = false
        baseSelection = []
        carriedSelection = []
    }
}

/// Holds the underlying AppKit scroll view and viewport frame for the active list/icon view.
final class FileAreaScrollStore: ObservableObject {
    weak var scrollView: NSScrollView?
    var viewportRect: CGRect = .zero
}

/// Zero-size bridge placed inside a SwiftUI ScrollView's content so we can find its backing
/// NSScrollView and scroll it continuously while marquee-dragging near an edge.
struct ScrollViewAccessor: NSViewRepresentable {
    let onResolve: (NSScrollView?) -> Void

    func makeNSView(context: Context) -> ScrollViewResolverView {
        let view = ScrollViewResolverView()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: ScrollViewResolverView, context: Context) {
        nsView.onResolve = onResolve
        nsView.resolve()
    }
}

final class ScrollViewResolverView: NSView {
    var onResolve: ((NSScrollView?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resolve()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        resolve()
    }

    func resolve() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let scrollView = self.enclosingScrollView else { return }
            self.onResolve?(scrollView)
        }
    }
}
