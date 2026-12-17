import AppKit
import SwiftUI

/// Native inline text field used for renaming: Return commits, Escape cancels, clicking away commits.
struct RenameField: NSViewRepresentable {
    let initialText: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: initialText)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 13)
        field.lineBreakMode = .byTruncatingMiddle
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        context.coordinator.field = field

        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
            if let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: 0, length: (field.stringValue as NSString).length)
            } else {
                field.selectText(nil)
            }
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RenameField
        weak var field: NSTextField?
        private var finished = false

        init(_ parent: RenameField) {
            self.parent = parent
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                finish(commit: true)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                finish(commit: false)
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            // Focus moved elsewhere (e.g. clicking a different row): keep the typed name.
            finish(commit: true)
        }

        private func finish(commit: Bool) {
            guard !finished else { return }
            finished = true
            let value = field?.stringValue ?? ""
            DispatchQueue.main.async { [parent] in
                if commit {
                    parent.onCommit(value)
                } else {
                    parent.onCancel()
                }
            }
        }
    }
}
