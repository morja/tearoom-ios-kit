import Foundation
import Observation
import StoreKit

#if canImport(UIKit)
import UIKit
#endif

/// One permanent one-time purchase (a non-consumable) through StoreKit 2, the counterpart of tearoom-android-kit's
/// `OneTimeUnlock`. Moved from Dahlia's `ProStore` (Dahlia IOS-9, QA-8) without storage, App Group or text (ADR-0002).
///
/// - Only a verified transaction unlocks.
/// - `start()` listens to `Transaction.updates` before anything else, finishes what is left unfinished, then reads the
///   entitlement and loads the price. Call it once at app launch, before the first scene.
/// - Every return to the foreground reads the entitlement again (`refresh()`, also called on its own on iOS).
/// - Restoring asks the App Store explicitly (`AppStore.sync()`).
/// - Ask to Buy is pending until approved, or until the next return to the foreground finds no purchase (a declined
///   request creates no transaction).
/// - A refund or a family share taken back removes the purchase, unless another valid entitlement remains.
/// - Checks run one after another, so an older check never overwrites a newer answer (REV-6).
/// - A new store region loads the price again; purchases turned off disable the buy button (REV-6).
/// - Offline, and while StoreKit's answer cannot be verified, the last verified state stays.
///
/// The app mirrors `state` (observable, or `states()` as a stream), persists `state.purchased` where it likes and
/// passes it back as `lastVerified` at the next launch.
@MainActor
@Observable
public final class OneTimeUnlock {
    /// The non-consumable in App Store Connect, passed in by the app.
    public let productID: String

    /// What a purchase screen shows; `purchased` is the value to persist.
    public private(set) var state: UnlockState

    /// Counts grants from transactions, so a check that started before one cannot take it back
    /// (`UnlockPolicy.mayRemove`).
    @ObservationIgnored private(set) var grants = 0

    /// Counts purchases that turned pending, so a `refresh()` only ends the wait it saw when it started, never a newer
    /// one (two overlapping checks, a new tap in between).
    @ObservationIgnored private var pendingAttempts = 0

    @ObservationIgnored private let reader: any EntitlementReading
    @ObservationIgnored private var product: Product?
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var storefrontListener: Task<Void, Never>?
    @ObservationIgnored private var foreground: (any NSObjectProtocol)?

    /// The store region the loaded product and price belong to (`Storefront.id`).
    @ObservationIgnored private var storefrontID: String?

    /// The last check asked for; the next one waits for it, so checks never overlap.
    @ObservationIgnored private var checking: Task<Bool, Never>?

    /// The start's sweep of unfinished transactions, the entitlement check and the price (the tests wait for it).
    @ObservationIgnored private(set) var startup: Task<Void, Never>?

    /// The open `states()` streams.
    @ObservationIgnored private var subscribers: [UUID: AsyncStream<UnlockState>.Continuation] = [:]

    /// - Parameters:
    ///   - productID: the product in App Store Connect, for example `one.tearoom.weatherfold.pro`.
    ///   - lastVerified: the `purchased` value the app stored last time; false on a fresh install.
    public convenience init(productID: String, lastVerified: Bool) {
        self.init(productID: productID, lastVerified: lastVerified, reader: StoreKitEntitlements())
    }

    init(productID: String, lastVerified: Bool, reader: any EntitlementReading) {
        self.productID = productID
        self.reader = reader
        state = UnlockState(purchased: lastVerified)
    }

    // MARK: - State stream

    /// The current state, then every change, for an app that mirrors it outside SwiftUI (a cache file, an App Group
    /// flag, widget reloads). Ends when the caller stops iterating.
    public func states() -> AsyncStream<UnlockState> {
        let (stream, continuation) = AsyncStream<UnlockState>.makeStream(bufferingPolicy: .bufferingNewest(16))
        let id = UUID()
        subscribers[id] = continuation
        continuation.yield(state)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.subscribers[id] = nil }
        }
        return stream
    }

    /// The only way `state` changes, so every change reaches the streams.
    private func update(_ change: (inout UnlockState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        state = next
        for continuation in subscribers.values { continuation.yield(next) }
    }

    // MARK: - Start and checks

    /// Listens to `Transaction.updates` first (an approved Ask to Buy, a purchase on another device, a refund, also
    /// those that happened while the app was closed), checks again on every return to the foreground, then finishes
    /// what is left unfinished, reads the entitlement and loads the price. Calling it twice does nothing.
    public func start() {
        guard listener == nil else { return }
        listen()
        listenToStorefront()
        observeForeground()
        startup = Task { [weak self] in
            for await result in Transaction.unfinished {
                await self?.receive(result)
            }
            await self?.check()
            await self?.loadPrice()
        }
    }

    /// Stops listening (tests end each store this way; an app keeps its store for its whole life).
    public func stop() {
        listener?.cancel()
        listener = nil
        storefrontListener?.cancel()
        storefrontListener = nil
        startup?.cancel()

        #if canImport(UIKit)
        if let foreground { NotificationCenter.default.removeObserver(foreground) }
        foreground = nil
        #endif
    }

    /// Reads the entitlement again, and the price if it is missing, purchases were turned off before, or the store region
    /// changed. Runs on its own on every return to the foreground (iOS); an app may call it too, for example when its
    /// purchase screen opens.
    ///
    /// A purchase that was already pending when the check started and is still not there afterwards is no longer
    /// treated as pending: no StoreKit API reports a declined Ask to Buy, so the button works again and a new tap sends a
    /// new request. An approval that comes later still unlocks through `Transaction.updates`. A purchase that turns
    /// pending while this check runs is left alone.
    public func refresh() async {
        let waitingFor = state.pending ? pendingAttempts : nil
        await check()

        if let waitingFor, waitingFor == pendingAttempts, state.pending, !state.purchased {
            update {
                $0.pending = false
                // "Waiting for approval" would now contradict the enabled button.
                if $0.message == .pending { $0.message = nil }
            }
        }

        await updatePrice()
    }

    func listen() {
        listener = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.receive(result)
            }
        }
    }

    /// A change of the App Store region while the app runs (the account's country changed in the settings).
    func listenToStorefront() {
        storefrontListener = Task { [weak self] in
            for await storefront in Storefront.updates {
                await self?.storefrontChanged(to: storefront.id)
            }
        }
    }

    /// `willEnterForeground`, not `didBecomeActive`: a return to the app, not every closed system sheet.
    func observeForeground() {
        #if canImport(UIKit)
        guard foreground == nil else { return }
        foreground = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        #endif
    }

    /// One transaction from `Transaction.updates`, `Transaction.unfinished` or a purchase.
    func receive(_ result: VerificationResult<Transaction>) async {
        await receive(UnlockTransaction(result)) {
            if case .verified(let transaction) = result { await transaction.finish() }
        }
    }

    /// The rule for one transaction; `finish` tells StoreKit it was handled (only verified ones of this product are
    /// finished, others belong to the app or were never signed).
    func receive(_ transaction: UnlockTransaction, finish: @Sendable () async -> Void) async {
        switch UnlockPolicy.effect(of: transaction, productID: productID) {
        case .grant:
            let was = state.purchased
            grant()
            await finish()
            // An approved Ask to Buy or a purchase on another device: say so once.
            if !was { post(.unlocked) }

        case .recheck:
            // A refund or a family share taken back: gone unless another purchase still counts.
            await finish()
            await check(reported: transaction)

        case .ignore:
            break
        }
    }

    /// Reads StoreKit's entitlements and the latest transaction (both work offline from StoreKit's own signed cache),
    /// with the revoked transaction an update `reported`; `confirmed` after a sync that went through. A removal is
    /// applied only if no grant arrived since `grantsBefore` (by default: since the call).
    ///
    /// Checks run one after another in the order they were asked for. Two overlapping checks could otherwise finish in
    /// the wrong order: one that read a valid entitlement before a refund would unlock again after the refund's own
    /// check had removed it, and an older empty answer would remove what a newer check had found (REV-6).
    ///
    /// Returns false when StoreKit's answer could not be verified (`UnlockPolicy.unverifiable`).
    @discardableResult
    func check(confirmed: Bool = false, reported: UnlockTransaction? = nil, grantsBefore: Int? = nil) async -> Bool {
        let startedAt = grantsBefore ?? grants
        let previous = checking
        let task = Task { @MainActor [weak self] () -> Bool in
            _ = await previous?.value
            guard let self else { return false }
            return await self.read(confirmed: confirmed, reported: reported, checkStartedAt: startedAt)
        }
        checking = task
        return await task.value
    }

    /// One check's reading and its result; only `check` calls it, so readings never overlap.
    private func read(confirmed: Bool, reported: UnlockTransaction?, checkStartedAt: Int) async -> Bool {
        let entitlements = await reader.currentEntitlements(for: productID)
        let latest = await reader.latest(for: productID)
        let next = UnlockPolicy.purchasedAfterCheck(
            cached: state.purchased,
            entitlements: entitlements,
            reported: [latest, reported].compactMap { $0 },
            confirmed: confirmed,
            productID: productID
        )
        apply(next, checkStartedAt: checkStartedAt)
        return !UnlockPolicy.unverifiable(entitlements: entitlements, productID: productID)
    }

    /// The result of a check that started when `grants` was `checkStartedAt`.
    func apply(_ next: Bool, checkStartedAt: Int) {
        if next {
            update {
                $0.pending = false
                $0.purchased = true
            }
        } else if state.purchased, UnlockPolicy.mayRemove(grantsWhenCheckStarted: checkStartedAt, grantsNow: grants) {
            update { $0.purchased = false }
        }
    }

    // MARK: - Price

    /// Loads the product and its localised price. A known price stays when the store cannot be reached.
    public func loadPrice() async {
        guard !state.loadingPrice else { return }
        guard AppStore.canMakePayments else {
            update { $0.priceProblem = .purchasesNotAllowed }
            return
        }

        update { $0.loadingPrice = true }
        defer { update { $0.loadingPrice = false } }

        do {
            // The region before the request: a change during it loads again (`storefrontChanged`).
            let region = await Storefront.current?.id
            if let found = try await Product.products(for: [productID]).first {
                product = found
                storefrontID = region
                update {
                    $0.price = found.displayPrice
                    $0.priceProblem = nil
                }
            } else if state.price == nil {
                update { $0.priceProblem = .productUnavailable }
            }
        } catch {
            if state.price == nil { update { $0.priceProblem = .storeUnreachable } }
        }
    }

    /// The price part of `refresh()`: loads the product when it is missing or purchases were off before, and again
    /// when the store region changed; turned-off purchases disable the button at once.
    private func updatePrice() async {
        guard AppStore.canMakePayments else {
            update { $0.priceProblem = .purchasesNotAllowed }
            return
        }
        if product == nil || state.priceProblem == .purchasesNotAllowed {
            await loadPrice()
            return
        }
        if let region = await Storefront.current?.id, region != storefrontID {
            await storefrontChanged(to: region)
        }
    }

    /// A new App Store region: the product and its price in the old currency are dropped and loaded again. Until the
    /// new price is there the button stays off; a store that cannot be reached says so as `storeUnreachable`.
    func storefrontChanged(to region: String) async {
        guard region != storefrontID, product != nil || state.price != nil else { return }
        product = nil
        update { $0.price = nil }
        await loadPrice()
    }

    // MARK: - Buy and restore

    /// Buys the product once a price is known. `purchase` runs the App Store's sheet: by default
    /// `Product.purchase()`; a SwiftUI app passes `{ try await purchaseAction($0) }` from `@Environment(\.purchase)`,
    /// a UIKit app `{ try await $0.purchase(confirmIn: scene) }`.
    public func buy(
        using purchase: @MainActor (Product) async throws -> Product.PurchaseResult = { try await $0.purchase() }
    ) async {
        guard let product, state.canBuy else { return }
        // Purchases may have been turned off (Screen Time) since the price loaded.
        guard AppStore.canMakePayments else {
            update { $0.priceProblem = .purchasesNotAllowed }
            return
        }

        update { $0.busy = true }
        defer { update { $0.busy = false } }

        do {
            switch try await purchase(product) {
            case .success(let result):
                let transaction = UnlockTransaction(result)
                if UnlockPolicy.effect(of: transaction, productID: productID) == .grant {
                    grant()
                    if case .verified(let verified) = result { await verified.finish() }
                    post(.unlocked)
                } else {
                    // Not signed by Apple (or already taken back): never unlocks.
                    post(.purchaseIncomplete)
                }

            case .pending:
                // An approval may already have arrived through the updates before the sheet returned.
                guard !state.purchased else { break }
                pendingAttempts += 1
                update { $0.pending = true }
                post(.pending)

            case .userCancelled:
                // A cancel is the user's choice; no message, as on Android.
                break

            @unknown default:
                post(.purchaseIncomplete)
            }
        } catch let error as StoreKitError {
            switch error {
            case .userCancelled: break
            case .networkError, .systemError, .notAvailableInStorefront: post(.purchaseNotStarted)
            default: post(.purchaseIncomplete)
            }
        } catch let error as Product.PurchaseError {
            switch error {
            case .purchaseNotAllowed: update { $0.priceProblem = .purchasesNotAllowed }
            case .productUnavailable: post(.purchaseNotStarted)
            default: post(.purchaseIncomplete)
            }
        } catch {
            post(.purchaseIncomplete)
        }
    }

    /// "Restore purchase": asks the App Store (it may ask to sign in), then reads the entitlement as confirmed. An
    /// App Store that cannot be reached, or an answer whose signature does not check out, changes nothing and says
    /// `storeUnreachable`. While a purchase waits for approval it says so instead of "not found", as the Android kit
    /// does, and the purchase stays pending until the next `refresh()`. A grant that arrives during the sync is never
    /// taken back by this restore's check.
    public func restore() async {
        guard !state.busy else { return }

        update { $0.busy = true }
        defer { update { $0.busy = false } }

        let grantsBefore = grants
        do {
            try await AppStore.sync()
        } catch {
            if case StoreKitError.userCancelled = error { return }
            post(.storeUnreachable)
            return
        }

        let answered = await check(confirmed: true, grantsBefore: grantsBefore)
        if !answered {
            post(.storeUnreachable)
        } else if state.purchased {
            post(.activeHere)
        } else if state.pending {
            post(.pending)
        } else {
            post(.notFound)
        }
    }

    /// The app has shown the message.
    public func clearMessage() {
        update { $0.message = nil }
    }

    // MARK: - Parts

    private func grant() {
        grants += 1
        update {
            $0.pending = false
            $0.purchased = true
        }
    }

    private func post(_ message: UnlockMessage) {
        // Always reaches the streams, also when the same code is posted twice in a row.
        if state.message == message { update { $0.message = nil } }
        update { $0.message = message }
    }
}
