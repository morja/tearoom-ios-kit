// StoreKitTest needs an iOS app around it: these run in the test host app only, never in `swift test` or the
// package scheme, where the first session hangs (ADR-0004).
#if os(iOS) && !SWIFT_PACKAGE

import Observation
import StoreKit
import StoreKitTest
import XCTest

@testable import TearoomUnlock

/// The flow against the local StoreKit configuration `Unlock.storekit` (1.99 €, Germany, Family Sharing on) with
/// StoreKitTest: price, first purchase, reinstall, restore, a purchase from elsewhere, cancel, Ask to Buy approved and
/// declined, a bad signature, another product, refund while running and at the next start, offline with and without
/// a purchase, the race between a check and a grant, overlapping checks, a new store region, a restore whose answer
/// cannot be verified, the state stream and the return to the foreground. Family
/// Sharing has its own file (`FamilySharingTests`). Moved from Dahlia's `ProStoreTests` (Dahlia IOS-9, IOS-13).
///
/// Each test starts from an empty transaction list, as a fresh install would.
@MainActor
final class OneTimeUnlockTests: StoreKitTestCase {
    // MARK: - Price

    func testThePriceComesFromTheStoreInEuro() async {
        let store = makeStore()
        await store.loadPrice()
        let price = store.state.price ?? ""
        XCTAssertTrue(price.contains("1,99") && price.contains("€"), "price \(price)")
        XCTAssertNil(store.state.priceProblem)
        XCTAssertTrue(store.state.canBuy)
    }

    // MARK: - First purchase

    func testAFirstPurchaseUnlocksAndSaysSo() async {
        let store = makeStore()
        XCTAssertFalse(store.state.purchased)
        await store.loadPrice()
        await store.buy()
        XCTAssertTrue(store.state.purchased)
        XCTAssertEqual(store.state.message, .unlocked)
        XCTAssertFalse(store.state.canBuy, "owned: no second purchase")
        XCTAssertFalse(store.state.busy)

        await storeKitCaughtUp()
        XCTAssertNotNil(proTransaction(), "StoreKitTest recorded it")
        let unfinished = await unfinishedCount()
        XCTAssertEqual(unfinished, 0, "the purchase is finished")
    }

    /// The app mirrors the state through the stream: the current value first, then each change.
    func testTheStateStreamCarriesTheVerifiedPurchase() async {
        let store = makeStore()
        let mirror = Mirror()
        let reader = Task { @MainActor in
            for await state in store.states() { mirror.states.append(state) }
        }
        defer { reader.cancel() }

        let first = await eventually(5) { !mirror.states.isEmpty }
        XCTAssertTrue(first)
        XCTAssertEqual(mirror.states.first?.purchased, false, "the current state comes first")

        await store.loadPrice()
        await store.buy()

        let mirrored = await eventually(10) { mirror.states.contains { $0.purchased && $0.message == .unlocked } }
        XCTAssertTrue(mirrored)
    }

    /// A reinstall: the app's stored value is gone, StoreKit's entitlement brings the purchase back without a restore.
    func testAReinstallGetsThePurchaseBackFromTheEntitlement() async {
        let first = makeStore()
        await first.loadPrice()
        await first.buy()
        XCTAssertTrue(first.state.purchased)

        let reinstalled = makeStore(lastVerified: false)
        XCTAssertFalse(reinstalled.state.purchased)
        await reinstalled.check()
        XCTAssertTrue(reinstalled.state.purchased)
    }

    /// The app starts with what it stored: purchased before StoreKit has answered anything.
    func testTheLastVerifiedStateCountsBeforeStoreKitAnswers() {
        XCTAssertTrue(makeStore(lastVerified: true).state.purchased)
        XCTAssertFalse(makeStore(lastVerified: false).state.purchased)
    }

    // MARK: - Restore

    func testRestoreConfirmsAnOwnedPurchase() async {
        let first = makeStore()
        await first.loadPrice()
        await first.buy()

        let reinstalled = makeStore(lastVerified: false)
        await reinstalled.restore()
        XCTAssertTrue(reinstalled.state.purchased)
        XCTAssertEqual(reinstalled.state.message, .activeHere)
        XCTAssertFalse(reinstalled.state.busy)
    }

    /// The restore button reached the App Store and it knows no purchase: a stale stored value goes.
    func testRestoreWithoutAPurchaseRemovesAStaleValue() async {
        let store = makeStore(lastVerified: true)
        await store.check()
        XCTAssertTrue(store.state.purchased, "nothing known yet: the stored value stays")
        await store.restore()
        XCTAssertFalse(store.state.purchased)
        XCTAssertEqual(store.state.message, .notFound)
    }

    // MARK: - Updates

    /// A purchase made elsewhere (another device of the account) arrives through `Transaction.updates`.
    func testAPurchaseFromElsewhereArrivesThroughTheUpdates() async throws {
        let store = makeStore()
        store.start()
        // The start's own check first, so the purchase can only come through the update (a check would unlock silently).
        await store.startup?.value
        // StoreKitTest records the purchase but may answer the call itself with an error; the update is what counts.
        _ = try? await session.buyProduct(identifier: Self.productID)
        let unlocked = await eventually { store.state.purchased && store.state.message == .unlocked }
        XCTAssertTrue(unlocked)
    }

    /// Another product of the same app neither unlocks nor is finished by the kit (it belongs to the app).
    func testAnotherProductNeverUnlocks() async throws {
        let store = makeStore()
        store.start()
        await store.startup?.value
        _ = try? await session.buyProduct(identifier: Self.otherProductID)
        _ = await Transaction.latest(for: Self.otherProductID)
        await store.refresh()
        XCTAssertFalse(store.state.purchased)
        XCTAssertNil(store.state.message)
    }

    // MARK: - Cancel, Ask to Buy, refused signature

    func testACancelChangesNothingAndSaysNothing() async throws {
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        let store = makeStore()
        await store.loadPrice()
        await store.buy()
        XCTAssertFalse(store.state.purchased)
        XCTAssertNil(store.state.message)
        XCTAssertTrue(store.state.canBuy, "the button works again")
    }

    func testAskToBuyIsPendingUntilApproved() async throws {
        session.askToBuyEnabled = true
        let store = makeStore()
        store.start()
        await store.startup?.value
        await store.buy()
        XCTAssertTrue(store.state.pending)
        XCTAssertFalse(store.state.purchased)
        XCTAssertEqual(store.state.message, .pending)
        XCTAssertFalse(store.state.canBuy, "a second purchase is blocked while one is pending")

        await storeKitCaughtUp()
        let waiting = try XCTUnwrap(proTransaction())
        XCTAssertTrue(waiting.pendingAskToBuyConfirmation)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)

        let unlocked = await eventually { store.state.purchased && store.state.message == .unlocked }
        XCTAssertTrue(unlocked)
        XCTAssertFalse(store.state.pending)
    }

    /// A declined Ask to Buy never unlocks, also not after a return to the app.
    ///
    /// At Apple a declined request creates no transaction. StoreKitTest (Xcode 27.2, iOS 27.2 simulators) records the
    /// declined transaction as failed but, within about a second, passes it on through StoreKit 2 as a verified
    /// entitlement without revocation, so a store that only reads StoreKit unlocks (report KIT-1). The kit
    /// follows StoreKit's verified entitlement on purpose and gets no workaround; the unlock is an expected, non-strict
    /// failure so the check stays green and passes again once StoreKitTest behaves like the App Store.
    func testADeclinedAskToBuyNeverUnlocks() async throws {
        session.askToBuyEnabled = true
        let store = makeStore()
        store.start()
        await store.startup?.value
        await store.buy()
        XCTAssertTrue(store.state.pending)

        await storeKitCaughtUp()
        let waiting = try XCTUnwrap(proTransaction())
        try session.declineAskToBuyTransaction(identifier: waiting.identifier)
        await storeKitCaughtUp()
        XCTAssertEqual(proTransaction()?.state, .failed, "StoreKitTest's own record: the request was declined")

        // A second for StoreKitTest's hand-over (it arrived after 0 to 0.5 s on iPhone 17 and 17e), then the check of a
        // return to the app; without the wait the test passed or failed by timing.
        try? await Task.sleep(for: .seconds(1))
        await store.refresh()
        XCTExpectFailure("StoreKitTest passes a declined Ask to Buy on as a verified entitlement (KIT-1)", strict: false) {
            XCTAssertFalse(store.state.purchased)
        }
    }

    /// A declined Ask to Buy frees the button at the next check (REV-6 KT3: before, only a restart did). At Apple a
    /// declined request leaves StoreKit with no entitlement; StoreKitTest's own decline hands one on (KIT-1), so the
    /// reader here reports what the App Store would: nothing. An approval that still comes later unlocks.
    func testADeclinedAskToBuyFreesTheButtonAtTheNextCheck() async throws {
        session.askToBuyEnabled = true
        let store = makeStore(reader: NoEntitlements())
        store.start()
        await store.startup?.value
        await store.buy()
        XCTAssertTrue(store.state.pending)
        XCTAssertFalse(store.state.canBuy)

        // The return to the app after the parent said no.
        await store.refresh()
        XCTAssertFalse(store.state.pending, "no purchase after the check: no longer waiting")
        XCTAssertFalse(store.state.purchased)
        XCTAssertTrue(store.state.canBuy, "a new tap sends a new request")
        XCTAssertNil(store.state.message, "no \"waiting for approval\" next to an enabled button")

        // The parent approves the first request after all: the update still unlocks.
        await storeKitCaughtUp()
        let waiting = try XCTUnwrap(proTransaction())
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        let unlocked = await eventually { store.state.purchased && store.state.message == .unlocked }
        XCTAssertTrue(unlocked)
    }

    /// Restore while a request waits for approval says so instead of "not found" and keeps the request pending, as on
    /// Android (REV-6 KT3).
    func testRestoreWhileAskToBuyIsPendingSaysPending() async throws {
        session.askToBuyEnabled = true
        let store = makeStore(reader: NoEntitlements())
        await store.loadPrice()
        await store.buy()
        XCTAssertTrue(store.state.pending)

        await store.restore()
        XCTAssertEqual(store.state.message, .pending)
        XCTAssertTrue(store.state.pending)
        XCTAssertFalse(store.state.purchased)
        XCTAssertFalse(store.state.busy)
    }

    func testAPurchaseWithABadSignatureNeverUnlocks() async throws {
        try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
        let store = makeStore()
        await store.loadPrice()
        await store.buy()
        XCTAssertFalse(store.state.purchased)
        XCTAssertEqual(store.state.message, .purchaseIncomplete)
        await store.check()
        XCTAssertFalse(store.state.purchased, "an unverified entitlement does not count either")
    }

    // MARK: - Refund

    func testARefundRemovesThePurchaseWhileTheAppRuns() async throws {
        let store = makeStore()
        store.start()
        await store.startup?.value
        await store.buy()
        XCTAssertTrue(store.state.purchased)

        await storeKitCaughtUp()
        try session.refundTransaction(identifier: try XCTUnwrap(proTransaction()).identifier)
        // StoreKitTest applies the refund a moment later and then sends the update; the store hears it while running.
        let removed = await eventually { !store.state.purchased }
        XCTAssertTrue(removed)
    }

    /// Refunded while the app was closed: the next start reads the revoked transaction and removes the stored value.
    func testARefundRemovesTheStoredValueAtTheNextStart() async throws {
        let first = makeStore()
        await first.loadPrice()
        await first.buy()
        await storeKitCaughtUp()
        try session.refundTransaction(identifier: try XCTUnwrap(proTransaction()).identifier)

        let next = makeStore(lastVerified: true)
        XCTAssertTrue(next.state.purchased, "stored")
        next.start()
        let removed = await eventually { !next.state.purchased }
        XCTAssertTrue(removed)
    }

    // MARK: - Foreground

    #if canImport(UIKit)
    /// A refund while the app was in the background, without the update listener: the return to the foreground reads
    /// the entitlement again on its own.
    func testAReturnToTheForegroundChecksAgain() async throws {
        let store = makeStore()
        await store.loadPrice()
        await store.buy()
        XCTAssertTrue(store.state.purchased)

        // Only the foreground observer, no update listener: the check must come from the return to the app.
        store.observeForeground()
        await storeKitCaughtUp()
        try session.refundTransaction(identifier: try XCTUnwrap(proTransaction()).identifier)
        let refunded = await eventually(10) { await Transaction.latest(for: Self.productID)?.unsafePayloadValue.revocationDate != nil }
        XCTAssertTrue(refunded, "StoreKitTest applied the refund")

        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        let removed = await eventually { !store.state.purchased }
        XCTAssertTrue(removed)
    }
    #endif

    // MARK: - Offline

    /// Nothing from StoreKit and the App Store unreachable: the last verified purchase stays, price and restore say why.
    func testOfflineWithAPurchaseKeepsIt() async throws {
        let offline = SKTestFailures.LoadProducts.generic(.networkError(URLError(.notConnectedToInternet)))
        try await session.setSimulatedError(offline, forAPI: .loadProducts)
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .appStoreSync)

        let store = makeStore(lastVerified: true)
        await store.refresh()
        XCTAssertTrue(store.state.purchased)
        XCTAssertEqual(store.state.priceProblem, .storeUnreachable)

        await store.restore()
        XCTAssertTrue(store.state.purchased, "an unreachable store never removes the purchase")
        XCTAssertEqual(store.state.message, .storeUnreachable)
    }

    func testOfflineWithoutAPurchaseHasNoPriceAndNoPurchase() async throws {
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        let store = makeStore()
        await store.refresh()
        XCTAssertFalse(store.state.purchased)
        XCTAssertNil(store.state.price)
        XCTAssertEqual(store.state.priceProblem, .storeUnreachable)
        XCTAssertFalse(store.state.canBuy)

        // Back online, the next return to the app loads the price.
        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await store.refresh()
        XCTAssertNotNil(store.state.price)
        XCTAssertNil(store.state.priceProblem)
    }

    // MARK: - Store region

    /// The App Store region changes while the app runs (REV-6): the price in the old currency goes and the new one is
    /// loaded; before, a loaded product was never asked again.
    func testANewStoreRegionLoadsThePriceAgain() async throws {
        let store = makeStore()
        store.start()
        await store.startup?.value
        XCTAssertTrue((store.state.price ?? "").contains("€"), "price \(store.state.price ?? "none")")

        session.storefront = "USA"
        let dollars = await eventually(10) { (store.state.price ?? "").contains("$") }
        XCTAssertTrue(dollars, "price \(store.state.price ?? "none")")
        XCTAssertFalse((store.state.price ?? "").contains("€"))
        XCTAssertTrue(store.state.canBuy)
    }

    /// The same change found by the next return to the app, without the live listener.
    func testTheNextCheckFindsANewStoreRegion() async throws {
        let store = makeStore()
        await store.refresh()
        XCTAssertTrue((store.state.price ?? "").contains("€"), "price \(store.state.price ?? "none")")

        session.storefront = "USA"
        let changed = await eventually(10) { await Storefront.current?.countryCode == "USA" }
        XCTAssertTrue(changed, "StoreKitTest switched the region")
        await store.refresh()
        XCTAssertTrue((store.state.price ?? "").contains("$"), "price \(store.state.price ?? "none")")
    }

    // MARK: - A restore whose answer cannot be verified

    /// The sync went through, but StoreKit holds the purchase only with a signature that does not check out (REV-6):
    /// that is a failed check, not a missing purchase. A stored purchase stays, nothing new unlocks, and the restore
    /// says the App Store could not confirm it instead of "not found".
    func testRestoreWithAnUnverifiableEntitlementKeepsTheStateAndSaysSo() async {
        let reader = ScriptedReader()
        let unsigned = UnlockTransaction(productID: Self.productID, verified: false, revoked: false, originalID: 1)
        await reader.set(entitlements: [unsigned], latest: unsigned)

        let owner = makeStore(lastVerified: true, reader: reader)
        await owner.restore()
        XCTAssertTrue(owner.state.purchased, "a failed check never removes")
        XCTAssertEqual(owner.state.message, .storeUnreachable)
        XCTAssertFalse(owner.state.busy)

        let fresh = makeStore(lastVerified: false, reader: reader)
        await fresh.restore()
        XCTAssertFalse(fresh.state.purchased, "an unverifiable entitlement never unlocks")
        XCTAssertEqual(fresh.state.message, .storeUnreachable)
    }

    // MARK: - The race between a check and a grant

    func testACheckThatStartedBeforeAGrantCannotTakeItBack() async throws {
        let store = makeStore()
        let before = store.grants
        // A verified transaction straight from the purchase's result: no wait for an update or for `latest`.
        let products = try await Product.products(for: [Self.productID])
        let product = try XCTUnwrap(products.first)
        guard case .success(let result) = try await product.purchase() else { return XCTFail("the purchase did not go through") }
        await store.receive(result)
        XCTAssertTrue(store.state.purchased)

        store.apply(false, checkStartedAt: before)
        XCTAssertTrue(store.state.purchased, "the older check's empty answer is ignored")
        store.apply(false, checkStartedAt: store.grants)
        XCTAssertFalse(store.state.purchased, "a check after the grant may remove it")
    }

    /// A check that read a valid entitlement before a refund must not unlock again after the refund's own check removed
    /// it (REV-6). The reader holds the older check after its reading; the refund arrives meanwhile.
    func testAnOlderCheckCannotUndoARefund() async {
        let purchase = UnlockTransaction(productID: Self.productID, verified: true, revoked: false, originalID: 1)
        let refunded = UnlockTransaction(productID: Self.productID, verified: true, revoked: true, originalID: 1)
        let reader = ScriptedReader()
        await reader.set(entitlements: [purchase], latest: purchase)
        let store = makeStore(lastVerified: true, reader: reader)

        // A return to the app: its check has read the valid entitlement and waits for the latest transaction.
        await reader.holdNextLatest()
        let older = Task { await store.check() }
        let held = await eventually(5) { await reader.isHolding }
        XCTAssertTrue(held)

        // Apple reports the refund meanwhile; before the fix its check ran at once and removed the purchase.
        await reader.set(entitlements: [], latest: refunded)
        let refund = Task { await store.receive(refunded) {} }
        try? await Task.sleep(for: .milliseconds(200))

        await reader.release()
        _ = await older.value
        await refund.value
        XCTAssertFalse(store.state.purchased, "the refund wins over the older check's valid entitlement")
    }

    /// An older empty answer must not remove what a newer check found (REV-6): a check's find does not count as a
    /// grant, so only the order of the checks protects it.
    func testAnOlderEmptyCheckCannotRemoveWhatANewerCheckFound() async {
        let purchase = UnlockTransaction(productID: Self.productID, verified: true, revoked: false, originalID: 1)
        let reader = ScriptedReader()
        let store = makeStore(lastVerified: false, reader: reader)

        // The start's check reads nothing yet and is held.
        await reader.holdNextLatest()
        let older = Task { await store.check() }
        let held = await eventually(5) { await reader.isHolding }
        XCTAssertTrue(held)

        // StoreKit has the purchase now; a return to the app checks again.
        await reader.set(entitlements: [purchase], latest: purchase)
        let newer = Task { await store.check() }
        try? await Task.sleep(for: .milliseconds(200))

        await reader.release()
        _ = await older.value
        _ = await newer.value
        XCTAssertTrue(store.state.purchased, "the newer check's entitlement stays")
    }

    func testStartingTwiceListensOnce() async {
        let store = makeStore()
        store.start()
        let first = store.startup
        store.start()
        XCTAssertTrue(first == store.startup, "the second start does nothing")
    }
}

/// What a test's stream reader has seen; observable, so `eventually` wakes on each new state.
@MainActor
@Observable
private final class Mirror {
    var states: [UnlockState] = []
}

/// StoreKit's answers as a test sets them. `holdNextLatest()` stops the next check after it has read the entitlements
/// and before `latest` returns (with what it was when the check asked), so a test can let another check or an update
/// overtake it; `release()` lets it finish.
private actor ScriptedReader: EntitlementReading {
    private var entitlements: [UnlockTransaction] = []
    private var latestTransaction: UnlockTransaction?
    private var holdNext = false
    private var gate: CheckedContinuation<Void, Never>?

    var isHolding: Bool { gate != nil }

    func set(entitlements: [UnlockTransaction], latest: UnlockTransaction?) {
        self.entitlements = entitlements
        latestTransaction = latest
    }

    func holdNextLatest() { holdNext = true }

    func release() {
        gate?.resume()
        gate = nil
    }

    func currentEntitlements(for productID: String) async -> [UnlockTransaction] { entitlements }

    func latest(for productID: String) async -> UnlockTransaction? {
        let seen = latestTransaction
        if holdNext {
            holdNext = false
            await withCheckedContinuation { gate = $0 }
        }
        return seen
    }
}

/// StoreKit as the App Store leaves it after a declined Ask to Buy: no entitlement, no transaction.
private struct NoEntitlements: EntitlementReading {
    func currentEntitlements(for productID: String) async -> [UnlockTransaction] { [] }
    func latest(for productID: String) async -> UnlockTransaction? { nil }
}

#endif
