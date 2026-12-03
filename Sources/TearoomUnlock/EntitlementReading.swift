import StoreKit

/// Where a check reads StoreKit's view of the purchase. The live reader asks StoreKit; the tests wrap it to add what
/// StoreKitTest cannot produce, a family-shared transaction (ADR-0003). Internal on purpose: apps never replace it.
protocol EntitlementReading: Sendable {
    /// The verified and unverified entitlements StoreKit holds for the product (works offline from its signed cache).
    func currentEntitlements(for productID: String) async -> [UnlockTransaction]

    /// The latest transaction for the product, which carries a revocation that happened while the app was closed.
    func latest(for productID: String) async -> UnlockTransaction?
}

struct StoreKitEntitlements: EntitlementReading {
    func currentEntitlements(for productID: String) async -> [UnlockTransaction] {
        var found: [UnlockTransaction] = []
        for await result in Transaction.currentEntitlements(for: productID) {
            found.append(UnlockTransaction(result))
        }
        return found
    }

    func latest(for productID: String) async -> UnlockTransaction? {
        await Transaction.latest(for: productID).map(UnlockTransaction.init)
    }
}
