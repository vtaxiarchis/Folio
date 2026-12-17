import Foundation

/// Watches a directory for changes with a DispatchSource and calls `onChange` (debounced) on a background queue.
final class DirectoryWatcher {
    private let fileDescriptor: Int32
    private var source: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?
    private var isCancelled = false

    init?(url: URL, onChange: @escaping () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        fileDescriptor = fd

        let queue = DispatchQueue(label: "dev.folio.directory-watcher", qos: .utility)
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .attrib, .extend, .revoke, .link],
            queue: queue
        )
        self.source = source

        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.debounceWorkItem?.cancel()
            let workItem = DispatchWorkItem { onChange() }
            self.debounceWorkItem = workItem
            queue.asyncAfter(deadline: .now() + 0.12, execute: workItem)
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
    }

    func stop() {
        guard !isCancelled else { return }
        isCancelled = true
        debounceWorkItem?.cancel()
        source?.cancel()
        source = nil
    }

    deinit {
        if !isCancelled {
            source?.cancel()
        }
    }
}
