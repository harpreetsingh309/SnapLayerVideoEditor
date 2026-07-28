import SwiftUI

struct RootView: View {
    @Bindable var creditManager: CreditManager
    @State private var showOnboarding = !OnboardingStore.hasCompleted
    @State private var path = NavigationPath()

    var body: some View {
        ZStack {
            NavigationStack(path: $path) {
                HomeView(
                    creditManager: creditManager,
                    onStart: { intent in
                        path.append(EditorRoute.launch(intent))
                    },
                    onOpenProject: { id in
                        path.append(EditorRoute.project(id))
                    }
                )
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: EditorRoute.self) { route in
                    switch route {
                    case .launch(let intent):
                        MainEditorView(
                            creditManager: creditManager,
                            initialTool: intent.initialTool,
                            onClose: popEditor
                        )
                        .toolbar(.hidden, for: .navigationBar)
                    case .project(let id):
                        MainEditorView(
                            creditManager: creditManager,
                            initialTool: .filters,
                            projectSnapshot: try? ProjectStore.load(id: id),
                            onClose: popEditor
                        )
                        .toolbar(.hidden, for: .navigationBar)
                    }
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

    private func popEditor() {
        if !path.isEmpty {
            path.removeLast()
        }
    }
}
