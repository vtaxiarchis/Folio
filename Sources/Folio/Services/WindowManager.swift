import AppKit
import SwiftUI

/// Coordinates native macOS window tabbing for Folio's SwiftUI windows.
///
/// Every window/tab owns its own `BrowserModel`, so navigation, history, selection and search
/// are independent. New tabs are created as SwiftUI windows and immediately merged into the
/// key window's native tab group.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private let windows = NSHashTable<NSWindow>.weakObjects()
    private weak var pendingTabTarget: NSWindow?

    private init() {}

    /// Marks the active browser window as the tab group target for the next SwiftUI window
    /// that appears. Falls back to the main window when a sheet currently owns key status.
    func prepareNewTab() {
        if let key = NSApp.keyWindow, windows.contains(key) {
            pendingTabTarget = key
        } else if let main = NSApp.mainWindow, windows.contains(main) {
            pendingTabTarget = main
        } else {
            pendingTabTarget = windows.allObjects.first { $0.isVisible }
        }
    }

    /// Called when a SwiftUI window hosting `ContentView` attaches to its `NSWindow`.
    func register(_ window: NSWindow) {
        window.tabbingIdentifier = "Folio"

        if !windows.contains(window) {
            windows.add(window)
        }

        if let target = pendingTabTarget {
            pendingTabTarget = nil
            if target !== window, windows.contains(target), target.isVisible || target.tabGroup != nil {
                target.addTabbedWindow(window, ordered: .above)
                window.makeKeyAndOrderFront(nil)
            }
        }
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
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            WindowManager.shared.register(window)
        }
    }
}
