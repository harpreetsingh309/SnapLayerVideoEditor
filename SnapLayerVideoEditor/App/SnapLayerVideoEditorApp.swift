import SwiftUI

@main
struct SnapLayerVideoEditorApp: App {
    @State private var creditManager = CreditManager()
    @State private var entitlementTask: Task<Void, Never>?

    var body: some Scene {
        WindowGroup {
            MainEditorView(creditManager: creditManager)
                .preferredColorScheme(.dark)
                .task {
                    await StoreKitEntitlementSync.syncUnlimitedPro(into: creditManager)
                    entitlementTask?.cancel()
                    entitlementTask = StoreKitEntitlementSync.listenForUpdates(creditManager: creditManager)
                }
        }
    }
}
