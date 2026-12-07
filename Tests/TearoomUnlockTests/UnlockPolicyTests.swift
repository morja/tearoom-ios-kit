import TearoomUnlock
import XCTest

/// The rules of `UnlockPolicy` without StoreKit, as tearoom-android-kit's `UnlockPolicyTest` has them for Play.
/// Moved from Dahlia's `ProPolicyTests`.
final class UnlockPolicyTests: XCTestCase {
    private let id = "one.tearoom.kit.test.pro"

    /// A transaction; `purchase` is its `originalID` (own purchase 1, a family member's 2 by default).
    private func t(
        _ verified: Bool = true,
        revoked: Bool = false,
        family: Bool = false,
        product: String? = nil,
        purchase: UInt64? = nil
    ) -> UnlockTransaction {
        UnlockTransaction(
            productID: product ?? id,
            verified: verified,
            revoked: revoked,
            familyShared: family,
            originalID: purchase ?? (family ? 2 : 1)
        )
    }

    private func check(cached: Bool, _ entitlements: [UnlockTransaction], latest: UnlockTransaction? = nil, confirmed: Bool = false) -> Bool {
        UnlockPolicy.purchasedAfterCheck(
            cached: cached,
            entitlements: entitlements,
            reported: [latest].compactMap { $0 },
            confirmed: confirmed,
            productID: id
        )
    }

    /// StoreKit's entitlement list can still hold a purchase whose revocation it has just reported.
    func testARevocationWinsOverAStaleEntitlementOfTheSamePurchase() {
        XCTAssertFalse(check(cached: true, [t()], latest: t(revoked: true)))
    }

    func testOnlyAVerifiedEntitlementOfTheProductUnlocks() {
        XCTAssertTrue(check(cached: false, [t()]))
        XCTAssertFalse(check(cached: false, [t(false)]))
        XCTAssertFalse(check(cached: false, [t(product: "other")]))
        XCTAssertFalse(check(cached: false, [t(revoked: true)]))
    }

    func testAFamilyShareCountsLikeAnOwnPurchase() {
        XCTAssertTrue(check(cached: false, [t(family: true)]))
    }

    func testAFamilyShareTakenBackRemovesIt() {
        XCTAssertFalse(check(cached: true, [], latest: t(revoked: true, family: true)))
        XCTAssertFalse(check(cached: true, [t(family: true)], latest: t(revoked: true, family: true)), "stale family entitlement")
    }

    func testAnOwnPurchaseStaysWhenTheFamilyShareIsTakenBack() {
        XCTAssertTrue(check(cached: true, [t()], latest: t(revoked: true, family: true)))
        XCTAssertTrue(check(cached: true, [t(), t(family: true)], latest: t(revoked: true, family: true)))
    }

    func testARefundReportedByAppleRemovesTheLastVerifiedState() {
        XCTAssertFalse(check(cached: true, [], latest: t(revoked: true)))
    }

    func testAnUnverifiedRefundDoesNotRemove() {
        XCTAssertTrue(check(cached: true, [], latest: t(false, revoked: true)))
    }

    func testARefundOfAnotherProductDoesNotRemove() {
        XCTAssertTrue(check(cached: true, [], latest: t(revoked: true, product: "other")))
    }

    func testNothingKnownKeepsTheLastVerifiedState() {
        XCTAssertTrue(check(cached: true, []))
        XCTAssertFalse(check(cached: false, []))
    }

    func testAConfirmedSyncWithoutThePurchaseRemovesIt() {
        XCTAssertFalse(check(cached: true, [], confirmed: true))
        XCTAssertTrue(check(cached: true, [t()], confirmed: true))
        XCTAssertTrue(check(cached: false, [t(family: true)], confirmed: true))
    }

    /// A sync that went through, but StoreKit holds the purchase only with a signature that does not check out: the
    /// check failed, it did not find the purchase missing (REV-6). Nothing unlocks, nothing is removed.
    func testAConfirmedSyncWithOnlyAnUnverifiableEntitlementKeepsTheLastVerifiedState() {
        XCTAssertTrue(check(cached: true, [t(false)], confirmed: true))
        XCTAssertFalse(check(cached: false, [t(false)], confirmed: true))
        XCTAssertFalse(check(cached: true, [t(false)], latest: t(revoked: true), confirmed: true), "a verified refund still removes")
    }

    func testUnverifiable() {
        XCTAssertTrue(UnlockPolicy.unverifiable(entitlements: [t(false)], productID: id))
        XCTAssertFalse(UnlockPolicy.unverifiable(entitlements: [t(false), t()], productID: id), "one verified is enough")
        XCTAssertFalse(UnlockPolicy.unverifiable(entitlements: [], productID: id))
        XCTAssertFalse(UnlockPolicy.unverifiable(entitlements: [t(false, product: "other")], productID: id))
    }

    func testUpdates() {
        XCTAssertEqual(UnlockPolicy.effect(of: t(), productID: id), .grant)
        XCTAssertEqual(UnlockPolicy.effect(of: t(family: true), productID: id), .grant)
        XCTAssertEqual(UnlockPolicy.effect(of: t(revoked: true), productID: id), .recheck)
        XCTAssertEqual(UnlockPolicy.effect(of: t(revoked: true, family: true), productID: id), .recheck)
        XCTAssertEqual(UnlockPolicy.effect(of: t(false), productID: id), .ignore)
        XCTAssertEqual(UnlockPolicy.effect(of: t(false, revoked: true), productID: id), .ignore)
        XCTAssertEqual(UnlockPolicy.effect(of: t(product: "other"), productID: id), .ignore)
    }

    func testAnOlderCheckCannotRemoveANewerGrant() {
        XCTAssertFalse(UnlockPolicy.mayRemove(grantsWhenCheckStarted: 0, grantsNow: 1))
        XCTAssertTrue(UnlockPolicy.mayRemove(grantsWhenCheckStarted: 1, grantsNow: 1))
    }

    func testCanBuy() {
        XCTAssertTrue(UnlockPolicy.canBuy(hasPrice: true, busy: false, pending: false, purchased: false))
        XCTAssertFalse(UnlockPolicy.canBuy(hasPrice: false, busy: false, pending: false, purchased: false))
        XCTAssertFalse(UnlockPolicy.canBuy(hasPrice: true, busy: true, pending: false, purchased: false))
        XCTAssertFalse(UnlockPolicy.canBuy(hasPrice: true, busy: false, pending: true, purchased: false))
        XCTAssertFalse(UnlockPolicy.canBuy(hasPrice: true, busy: false, pending: false, purchased: true))
        XCTAssertFalse(
            UnlockPolicy.canBuy(hasPrice: true, busy: false, pending: false, purchased: false, purchasesAllowed: false),
            "a price from before purchases were turned off does not enable the button"
        )
    }

    /// The state's button follows the price problem: purchases turned off disable it with the old price still shown.
    func testTheStatesButtonIsOffWhilePurchasesAreNotAllowed() {
        var state = UnlockState(purchased: false)
        state.price = "1,99 €"
        XCTAssertTrue(state.canBuy)
        state.priceProblem = .purchasesNotAllowed
        XCTAssertFalse(state.canBuy)
        state.priceProblem = .storeUnreachable
        XCTAssertTrue(state.canBuy, "a known price stays usable while the store is briefly unreachable")
    }
}
