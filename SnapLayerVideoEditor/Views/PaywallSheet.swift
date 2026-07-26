import StoreKit
import SwiftUI

struct PaywallSheet: View {
    @Environment(\.dismiss) private var dismiss
    let creditManager: CreditManager

    @State private var restoreMessage: String?
    @State private var isRestoring = false

    private let extraExportsID = StoreKitEntitlementSync.extraExportsID
    private let unlimitedProID = StoreKitEntitlementSync.unlimitedProID

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("You've used today's free exports")
                            .font(.title2.bold())
                        Text("Keep editing on-device. Unlock more exports or go unlimited — no uploads, ever.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    ProductView(id: extraExportsID) {
                        Image(systemName: "bolt.fill")
                    }
                    .productViewStyle(.compact)
                    .onInAppPurchaseCompletion { _, result in
                        handlePurchase(result: result, productID: extraExportsID)
                    }

                    ProductView(id: unlimitedProID) {
                        Image(systemName: "crown.fill")
                    }
                    .productViewStyle(.compact)
                    .onInAppPurchaseCompletion { _, result in
                        handlePurchase(result: result, productID: unlimitedProID)
                    }

                    Button {
                        Task { await restorePurchases() }
                    } label: {
                        HStack {
                            if isRestoring {
                                ProgressView()
                            }
                            Text(isRestoring ? "Restoring…" : "Restore Purchases")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRestoring)

                    if let restoreMessage {
                        Text(restoreMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Text("SnapLayer never collects personal data. All editing stays on your device.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Upgrade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func handlePurchase(result: Result<Product.PurchaseResult, Error>, productID: String) {
        guard case .success(let purchaseResult) = result else { return }
        switch purchaseResult {
        case .success(let verification):
            guard case .verified(let transaction) = verification else { return }
            applyEntitlement(productID: productID)
            Task { await transaction.finish() }
            dismiss()
        case .userCancelled, .pending:
            break
        @unknown default:
            break
        }
    }

    private func applyEntitlement(productID: String) {
        if productID == unlimitedProID {
            creditManager.grantUnlimitedPro()
        } else if productID == extraExportsID {
            creditManager.addCredits(10)
        }
    }

    @MainActor
    private func restorePurchases() async {
        isRestoring = true
        defer { isRestoring = false }

        var restoredPro = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == unlimitedProID {
                creditManager.grantUnlimitedPro()
                restoredPro = true
            }
        }

        if restoredPro {
            restoreMessage = "Unlimited Pro restored."
            dismiss()
        } else {
            restoreMessage = "No previous Unlimited Pro purchase found for this Apple ID."
        }
    }
}
