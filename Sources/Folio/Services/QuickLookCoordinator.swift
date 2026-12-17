import AppKit
import QuickLookUI

/// Bridges SwiftUI selection state to the system Quick Look panel.
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCoordinator()

    private var urls: [URL] = []

    private override init() {
        super.init()
    }

    func toggle(urls newURLs: [URL]) {
        guard !newURLs.isEmpty else { return }
        guard let panel = QLPreviewPanel.shared() else {
            newURLs.forEach { NSWorkspace.shared.open($0) }
            return
        }
        if panel.isVisible, Set(urls) == Set(newURLs) {
            panel.orderOut(nil)
            return
        }
        urls = newURLs
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    // MARK: - QLPreviewPanelDataSource

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }

    // MARK: - QLPreviewPanelDelegate

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        if event.charactersIgnoringModifiers == " " {
            panel.orderOut(nil)
            return true
        }
        return false
    }
}
