import AppKit
import SwiftUI

/// Coordinates native macOS window tabbing for Folio's browser windows.
///
/// Every window/tab owns its own `BrowserModel`, so navigation, history, selection and search
/// are independent.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private let windows = NSHashTable<NSWindow>.weakObjects()

    private init() {}

    /// Called when a browser window hosting `ContentView` attaches to its `NSWindow`.
    func register(_ window: NSWindow) {
        window.tabbingIdentifier = "Folio"
        if !windows.contains(window) {
            windows.add(window)
        }
    }

    private var activeBrowserWindow: NSWindow? {
        if let key = NSApp.keyWindow, windows.contains(key) {
            return key
        }
        if let main = NSApp.mainWindow, windows.contains(main) {
            return main
        }
        return windows.allObjects.first { $0.isVisible }
    }

    /// Creates a new browser window and merges it directly into the active window's native tab
    /// group. Building the window ourselves (instead of opening a separate SwiftUI window and
    /// merging it) avoids the frame flash/jitter from the temporary cascade window.
    @discardableResult
    func openNewTab() -> Bool {
        guard let target = activeBrowserWindow else { return false }

        let root = ContentView()
            .frame(minWidth: 860, idealWidth: 1120, minHeight: 500, idealHeight: 700)
        let hostingController = NSHostingController(rootView: root)
        let frame = target.frame

        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hostingController
        window.tabbingIdentifier = "Folio"
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setFrame(frame, display: false)

        target.addTabbedWindow(window, ordered: .above)
        window.makeKeyAndOrderFront(nil)
        return true
    }
}

/// Invisible helper that reports the hosting `NSWindow` once SwiftUI attaches the view.
struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowObservingView {
        WindowObservingView()
    }

    func updateNSView(_ nsView: WindowObservingView, context: Context) {
        nsView.reportWindowIfNeeded()
    }
}

final class WindowObservingView: NSView {
    private weak var reportedWindow: NSWindow?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reportWindowIfNeeded()
    }

    func reportWindowIfNeeded() {
        guard let window, reportedWindow !== window else { return }
        reportedWindow = window
        WindowManager.shared.register(window)
    }
}
