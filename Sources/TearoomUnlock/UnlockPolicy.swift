// The rules of one permanent one-time purchase, the counterpart of tearoom-android-kit's `UnlockPolicy`: only a
// verified purchase counts; Apple reporting a refund or a revoked family share removes it unless another purchase
// still counts; a store that cannot be asked never removes it. Pure, so every case is tested without StoreKit.
// Moved from Dahlia's `ProPolicy` (Dahlia IOS-9) with the product ID passed in.

public enum UnlockPolicy {
    /// A transaction that unlocks: this product, signed by Apple, not taken back. Family shares count too.
    public static func counts(_ t: UnlockTransaction, productID: String) -> Bool {
        t.productID == productID && t.verified && !t.revoked
    }

    /// Whether the product is purchased after reading StoreKit: the current entitlements; the transactions Apple
    /// reported (the latest transaction for the product, and the update that asked for this check); and whether the
    /// App Store just answered a sync (`confirmed`, the restore button).
    ///
    /// - A verified entitlement unlocks, unless Apple reported that same purchase as revoked (StoreKit's entitlement
    ///   list can lag a moment behind the revocation it has just sent).
    /// - A verified revoked transaction otherwise removes the purchase: a refund, or a family share taken back.
    /// - A sync that went through without either removes it (the purchase belongs to another Apple Account).
    /// - Otherwise nothing is known (offline, StoreKit's cache not filled yet): the last verified value stays.
    public static func purchasedAfterCheck(
        cached: Bool,
        entitlements: [UnlockTransaction],
        reported: [UnlockTransaction],
        confirmed: Bool,
        productID: String
    ) -> Bool {
        let revoked = reported.filter { $0.productID == productID && $0.verified && $0.revoked }
        let revokedIDs = Set(revoked.map(\.originalID))

        if entitlements.contains(where: { counts($0, productID: productID) && !revokedIDs.contains($0.originalID) }) {
            return true
        }
        if !revoked.isEmpty { return false }
        if confirmed { return false }
        return cached
    }

    /// What one transaction from `Transaction.updates`, `Transaction.unfinished` or a purchase means.
    public enum UpdateEffect: Equatable, Sendable {
        /// It unlocks.
        case grant
        /// A refund or revocation: ask StoreKit again, which removes the purchase unless another entitlement remains.
        case recheck
        /// Another product, or a signature that does not check out: it neither unlocks nor removes.
        case ignore
    }

    public static func effect(of t: UnlockTransaction, productID: String) -> UpdateEffect {
        guard t.productID == productID, t.verified else { return .ignore }
        return t.revoked ? .recheck : .grant
    }

    /// A check that started before the latest grant must not remove it: StoreKit's entitlements can lag behind a
    /// transaction that has just arrived (the race between the check at app start and `Transaction.updates`).
    public static func mayRemove(grantsWhenCheckStarted: Int, grantsNow: Int) -> Bool {
        grantsWhenCheckStarted == grantsNow
    }

    /// Whether a buy button is enabled: a price, nothing running, nothing pending, not owned.
    public static func canBuy(hasPrice: Bool, busy: Bool, pending: Bool, purchased: Bool) -> Bool {
        hasPrice && !busy && !pending && !purchased
    }
}
