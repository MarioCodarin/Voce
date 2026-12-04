import AppKit
import SwiftUI

/// Settings window hosting the tabbed SwiftUI `PreferencesView`.
@MainActor
final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    private let draft = ProviderDraft()

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 650),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = Copy.settings
        window.minSize = NSSize(width: 580, height: 540)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let view = PreferencesView(draft: draft) { [weak self] in
            self?.window?.performClose(nil)
        }
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        if window?.isVisible != true {
            draft.reload()
        }
        super.showWindow(sender)
    }
}
