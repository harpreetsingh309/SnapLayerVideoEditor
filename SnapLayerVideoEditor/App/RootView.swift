import SwiftUI

struct RootView: View {
    @Bindable var creditManager: CreditManager
    @State private var showOnboarding = !OnboardingStore.hasCompleted

    var body: some View {
        ZStack {
            MainEditorView(creditManager: creditManager)

            if showOnboarding {
                OnboardingView {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        showOnboarding = false
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.45), value: showOnboarding)
    }
}
