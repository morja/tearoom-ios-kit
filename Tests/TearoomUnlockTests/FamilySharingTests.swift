// StoreKitTest needs an iOS app around it: these run in the test host app only, never in `swift test` or the
// package scheme, where the first session hangs (ADR-0004).
#if os(iOS) && !SWIFT_PACKAGE

import StoreKit
import StoreKitTest
import XCTest

@testable import TearoomUnlock

/// Family Sharing in the flow. StoreKitTest cannot produce a family-shared transaction (no such option in
/// `SKTestSession` or the configuration file, Xcode 27.2), so a family member's purchase is added on top of the real
/// session: `FamilyReader` adds it to what StoreKit reports, and its update goes through the same entry as StoreKit's
/// (ADR-0003). The own purchase in the last case is a real StoreKitTest purchase.
@MainActor
final class FamilySharingTests: StoreKitTestCase {
    /// A family member's purchase arriving through the updates unlocks like an own purchase and says so.
    func testAFamilyShareUnlocksLikeAnOwnPurchase() async {
        let family = FamilyCircle()
        let store = makeStore(reader: FamilyReader(circle: family))
        store.start()
        await store.startup?.value
        XCTAssertFalse(store.state.purchased)

        let share = await family.share()
        await store.receive(share) {}
        XCTAssertTrue(store.state.purchased)
        XCTAssertEqual(store.state.message, .unlocked)
    }

    /// A reinstall on the family member's device: the shared entitlement brings it back without a restore.
    func testAFamilyShareComesBackFromTheEntitlement() async {
        let family = FamilyCircle()
        _ = await family.share()
        let store = makeStore(reader: FamilyReader(circle: family))
        await store.check()
        XCTAssertTrue(store.state.purchased)

        await store.restore()
        XCTAssertTrue(store.state.purchased, "a confirmed sync keeps a shared purchase")
        XCTAssertEqual(store.state.message, .activeHere)
    }

    /// The family organiser stops sharing while the app runs: the revoked transaction arrives and removes it.
    func testTakingTheFamilyShareBackRemovesIt() async {
        let family = FamilyCircle()
        let store = makeStore(reader: FamilyReader(circle: family))
        store.start()
        await store.startup?.value
        await store.receive(await family.share()) {}
        XCTAssertTrue(store.state.purchased)

        let revoked = await family.takeBack()
        await store.receive(revoked) {}
        XCTAssertFalse(store.state.purchased)
    }

    /// Taken back while the app was closed: the next start reads the revoked latest transaction and removes the
    /// stored value.
    func testAFamilyShareTakenBackWhileClosedGoesAtTheNextStart() async {
        let family = FamilyCircle()
        _ = await family.share()
        _ = await family.takeBack()
        let store = makeStore(lastVerified: true, reader: FamilyReader(circle: family))
        store.start()
        let removed = await eventually { !store.state.purchased }
        XCTAssertTrue(removed)
    }

    /// An own purchase survives the loss of a family share: the own entitlement still counts.
    func testAnOwnPurchaseSurvivesLosingTheFamilyShare() async throws {
        let family = FamilyCircle()
        let store = makeStore(reader: FamilyReader(circle: family))
        await store.receive(await family.share()) {}
        XCTAssertTrue(store.state.purchased)

        // An own purchase on another device of the same Apple Account, recorded by StoreKitTest.
        _ = try? await session.buyProduct(identifier: Self.productID)
        let own = await eventually(10) { await StoreKitEntitlements().currentEntitlements(for: Self.productID).contains { $0.verified } }
        XCTAssertTrue(own, "StoreKitTest holds the own entitlement")

        let revoked = await family.takeBack()
        await store.receive(revoked) {}
        XCTAssertTrue(store.state.purchased, "the own purchase still counts")

        // Also at the next start, when the revoked family transaction is the latest one.
        let next = makeStore(lastVerified: true, reader: FamilyReader(circle: family))
        await next.check()
        XCTAssertTrue(next.state.purchased)
    }
}

/// A family member's purchase of the test product, shared with this account until it is taken back.
actor FamilyCircle {
    /// The shared purchase while the share holds.
    private(set) var entitlement: UnlockTransaction?

    /// The revoked transaction once the share was taken back; StoreKit reports it as the latest transaction.
    private(set) var revoked: UnlockTransaction?

    private let purchase = UnlockTransaction(
        productID: StoreKitTestCase.productID,
        verified: true,
        revoked: false,
        familyShared: true,
        originalID: 9_000_001
    )

    func share() -> UnlockTransaction {
        entitlement = purchase
        revoked = nil
        return purchase
    }

    func takeBack() -> UnlockTransaction {
        var gone = purchase
        gone.revoked = true
        entitlement = nil
        revoked = gone
        return gone
    }
}

/// StoreKit's view plus the family member's purchase.
struct FamilyReader: EntitlementReading {
    let circle: FamilyCircle
    private let storeKit = StoreKitEntitlements()

    func currentEntitlements(for productID: String) async -> [UnlockTransaction] {
        let own = await storeKit.currentEntitlements(for: productID)
        guard let shared = await circle.entitlement, shared.productID == productID else { return own }
        return own + [shared]
    }

    func latest(for productID: String) async -> UnlockTransaction? {
        if let revoked = await circle.revoked, revoked.productID == productID { return revoked }
        return await storeKit.latest(for: productID)
    }
}

#endif
