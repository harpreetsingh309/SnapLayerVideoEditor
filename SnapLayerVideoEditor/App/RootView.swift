import SwiftUI

struct RootView: View {
    @Bindable var creditManager: CreditManager
    @State private var showOnboarding = !OnboardingStore.hasCompleted
    @State private var path = NavigationPath()

    var body: some View {
        ZStack {
            NavigationStack(path: $path) {
                HomeView(creditManager: creditManager) { intent in
                    path.append(intent)
                }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: EditorLaunchIntent.self) { intent in
                    MainEditorView(
                        creditManager: creditManager,
                        initialTool: intent.initialTool,
                        onClose: {
                            if !path.isEmpty {
                                path.removeLast()
                            }
                        }
                    )
                    .toolbar(.hidden, for: .navigationBar)
                }
            }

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
