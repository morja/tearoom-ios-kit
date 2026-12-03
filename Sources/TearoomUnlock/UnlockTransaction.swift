import StoreKit

/// What the rules need to know about one StoreKit transaction, independent of StoreKit, so `UnlockPolicy` can be
/// tested without it.
public struct UnlockTransaction: Equatable, Sendable {
    public var productID: String

    /// StoreKit checked Apple's signature (`VerificationResult.verified`).
    public var verified: Bool

    /// Refunded, or the family share was taken back (`revocationDate` is set).
    public var revoked: Bool

    /// Bought by a family member and shared with this Apple Account; counts like an own purchase.
    public var familyShared: Bool

    /// The purchase this transaction belongs to (`originalID`), so a revoked purchase is recognised in an entitlement
    /// list that still holds it.
    public var originalID: UInt64

    public init(productID: String, verified: Bool, revoked: Bool, familyShared: Bool = false, originalID: UInt64 = 0) {
        self.productID = productID
        self.verified = verified
        self.revoked = revoked
        self.familyShared = familyShared
        self.originalID = originalID
    }

    /// Describes a transaction as StoreKit delivered it; an unverified one keeps its fields but `verified` is false.
    public init(_ result: VerificationResult<Transaction>) {
        let verified: Bool
        let transaction: Transaction

        switch result {
        case .verified(let t):
            verified = true
            transaction = t
        case .unverified(let t, _):
            verified = false
            transaction = t
        }

        self.init(
            productID: transaction.productID,
            verified: verified,
            revoked: transaction.revocationDate != nil,
            familyShared: transaction.ownershipType == .familyShared,
            originalID: transaction.originalID
        )
    }
}
