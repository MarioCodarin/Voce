import AppKit
import SwiftUI

/// Sheet controller hosting SwiftUI `SpeakerRenameView`.
@MainActor
final class SpeakerRenameSheet: NSWindowController, NSWindowDelegate {
    private var didSave = false

    init(indices: [Int], names: [Int: String], label: String, onSave: @escaping ([Int: String], Bool) -> Void) {
        let height = min(740, 260 + indices.count * 40)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: CGFloat(height)),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = Copy.speakerSheetTitle
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let root = SpeakerRenameView(
            indices: indices,
            names: names,
            onCancel: { [weak self] in self?.dismiss() },
            onSave: { [weak self] updatedNames, addToGlossary in
                guard let self, !self.didSave else { return }
                self.didSave = true
                self.dismiss()
                onSave(updatedNames, addToGlossary)
            }
        )
        window.contentViewController = NSHostingController(rootView: root)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func present(asSheetFor parent: NSWindow) {
        guard let window else { return }
        parent.beginSheet(window)
    }

    private func dismiss() {
        if let window, let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window?.orderOut(nil)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !didSave, let window, let parent = window.sheetParent else { return }
        parent.endSheet(window)
    }
}
