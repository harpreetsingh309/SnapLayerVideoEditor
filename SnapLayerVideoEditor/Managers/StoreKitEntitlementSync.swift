import Foundation
import StoreKit

/// Listens for StoreKit entitlement updates and keeps CreditManager in sync.
enum StoreKitEntitlementSync {
    static let unlimitedProID = "com.snaplayer.unlimited_pro"
    static let extraExportsID = "com.snaplayer.extra10exports"

    @MainActor
    static func syncUnlimitedPro(into creditManager: CreditManager) async {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == unlimitedProID {
                creditManager.grantUnlimitedPro()
                return
            }
        }
    }

    static func listenForUpdates(creditManager: CreditManager) -> Task<Void, Never> {
        Task.detached {
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                if transaction.productID == unlimitedProID {
                    await MainActor.run {
                        creditManager.grantUnlimitedPro()
                    }
                } else if transaction.productID == extraExportsID {
                    await MainActor.run {
                        creditManager.addCredits(10)
                    }
                }
                await transaction.finish()
            }
        }
    }
}
