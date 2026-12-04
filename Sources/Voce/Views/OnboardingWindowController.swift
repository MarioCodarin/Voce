import AppKit
import SwiftUI

/// First-run setup sheet hosting SwiftUI `OnboardingView`.
@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    var onFinish: (() -> Void)?
    var onSkip: (() -> Void)?

    private let draft = ProviderDraft()
    private var didFinish = false

    init(pendingFileName: String?) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 680),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = Copy.onboardingTitle
        window.minSize = NSSize(width: 520, height: 560)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let root = OnboardingView(
            pendingFileName: pendingFileName,
            draft: draft,
            onFinish: { [weak self] in
                guard let self else { return }
                self.didFinish = true
                self.onFinish?()
            },
            onSkip: { [weak self] in
                guard let self else { return }
                self.didFinish = true
                self.onSkip?()
            }
        )
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) {
        guard !didFinish else { return }
        didFinish = true
        onSkip?()
    }
}
