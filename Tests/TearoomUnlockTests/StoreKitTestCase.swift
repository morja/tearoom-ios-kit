// StoreKitTest needs an iOS app around it: these run in the test host app only, never in `swift test` or the
// package scheme, where the first session hangs (ADR-0004).
#if os(iOS) && !SWIFT_PACKAGE

import StoreKit
import StoreKitTest
import XCTest

@testable import TearoomUnlock

/// The StoreKitTest session and the helpers the flow tests share. Each test starts from an empty transaction list;
/// every store a test made stops listening at the end, so no listener of an earlier test takes an update.
@MainActor
class StoreKitTestCase: XCTestCase {
    nonisolated static let productID = "one.tearoom.kit.test.pro"
    nonisolated static let otherProductID = "one.tearoom.kit.test.other"

    var session: SKTestSession!
    private var stores: [OneTimeUnlock] = []

    override func setUp() async throws {
        let url = try XCTUnwrap(Bundle(for: StoreKitTestCase.self).url(forResource: "Unlock", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        // Storefront Germany and locale German come from the configuration file.
        session.disableDialogs = true
    }

    override func tearDown() async throws {
        for store in stores {
            store.stop()
            // Its start may still be finishing transactions; it must not reach into the next test.
            await store.startup?.value
        }
        stores = []

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        try await session.setSimulatedError(nil, forAPI: .verification)
        session.askToBuyEnabled = false
        // The region of the configuration file, only where a test changed it: setting it disturbs StoreKitTest's next
        // purchases and refunds for a moment.
        if session.storefront != "DEU" { session.storefront = "DEU" }

        // What a test left unfinished (another product, a bad signature) is finished, so no test starts with a
        // transaction waiting; a fresh install has none.
        for await result in Transaction.unfinished { await result.unsafePayloadValue.finish() }
        session.clearTransactions()
    }

    func makeStore(lastVerified: Bool = false, reader: (any EntitlementReading)? = nil) -> OneTimeUnlock {
        let store = OneTimeUnlock(productID: Self.productID, lastVerified: lastVerified, reader: reader ?? StoreKitEntitlements())
        stores.append(store)
        return store
    }

    /// One round trip through StoreKit's own connection, so StoreKitTest has taken in what the store did (a purchase
    /// and its finish) before the test acts on the session's separate connection. Without it a refund right after a
    /// purchase was sometimes lost (Dahlia IOS-13).
    func storeKitCaughtUp() async {
        _ = await Transaction.latest(for: Self.productID)
    }

    func proTransaction() -> SKTestTransaction? {
        session.allTransactions().last { $0.productIdentifier == Self.productID }
    }

    func unfinishedCount() async -> Int {
        var count = 0
        for await result in Transaction.unfinished where result.unsafePayloadValue.productID == Self.productID {
            count += 1
        }
        return count
    }

    /// Waits until `condition` holds. The store is observable, so the wait wakes on each change of what `condition`
    /// reads instead of polling. `timeout` only bounds a failure.
    func eventually(_ timeout: TimeInterval = 30, _ condition: @escaping @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(timeout)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            await nextChange(of: condition, before: deadline)
        }
        return true
    }

    /// Waits until an async `condition` holds, asking StoreKit every 50 ms (StoreKit has nothing to observe).
    func eventually(_ timeout: TimeInterval = 30, _ condition: @escaping @MainActor () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(timeout)
        while await !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    /// Returns once anything `condition` reads has changed, or at the deadline.
    private func nextChange(of condition: @escaping @MainActor () -> Bool, before deadline: ContinuousClock.Instant) async {
        let once = ResumeOnce()
        let sleeper = Task { @MainActor in
            try? await Task.sleep(until: deadline)
            once.resume()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            once.wait(with: continuation)
            withObservationTracking { _ = condition() } onChange: { Task { @MainActor in once.resume() } }
        }
        sleeper.cancel()
    }
}

/// A continuation resumed by whichever comes first, the change or the deadline; a resume before the wait began counts.
@MainActor
private final class ResumeOnce {
    private var continuation: CheckedContinuation<Void, Never>?
    private var resumed = false

    func wait(with continuation: CheckedContinuation<Void, Never>) {
        if resumed { continuation.resume() } else { self.continuation = continuation }
    }

    func resume() {
        resumed = true
        continuation?.resume()
        continuation = nil
    }
}

#endif
