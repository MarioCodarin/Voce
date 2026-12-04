import SwiftUI

/// Root SwiftUI view hosted inside `VoceController`'s `DropHostView`.
struct MainContentView: View {
    @Bindable var state: VoceAppState
    let actions: VoceActions

    var body: some View {
        ZStack {
            VoceTheme.bg.ignoresSafeArea()

            switch state.screen {
            case .idle:
                IdleScreen(state: state, actions: actions)
                    .transition(.opacity)
            case .working:
                WorkingScreen(state: state, onCancel: actions.cancelWork)
                    .transition(.opacity)
            case .done:
                ResultScreen(state: state, actions: actions)
                    .transition(.opacity)
            }
        }
        .animation(Motion.reduced ? nil : .easeOut(duration: Motion.standard), value: state.screen)
    }
}
