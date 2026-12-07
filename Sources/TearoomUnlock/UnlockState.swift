// Codes and state a purchase screen shows. No text: apps map each code to their own strings (ADR-0002).

/// Why no price can be shown.
public enum PriceProblem: Equatable, Sendable {
    /// Purchases are turned off on this device (Screen Time): `AppStore.canMakePayments` is false. Disables the buy
    /// button also while a price from before is still shown.
    case purchasesNotAllowed

    /// The App Store answered without the product.
    case productUnavailable

    /// The App Store could not be reached.
    case storeUnreachable
}

/// Feedback for one purchase or restore. Apps map each code to their own text and clear it once shown.
public enum UnlockMessage: Equatable, Sendable {
    /// A purchase completed and unlocked: bought here, an approved Ask to Buy, or a purchase from another device.
    case unlocked

    /// The purchase waits for approval (Ask to Buy) or a payment; it unlocks once approved.
    case pending

    /// Restore: the App Store confirms the purchase for this Apple Account.
    case activeHere

    /// Restore: the App Store knows no purchase for this Apple Account (it may belong to another one).
    case notFound

    /// Restore: the App Store could not be asked, or its answer could not be verified (a signature that does not
    /// check out); the last verified state stays.
    case storeUnreachable

    /// The App Store did not open its purchase sheet (offline, not offered in this storefront).
    case purchaseNotStarted

    /// The purchase ended without a verified transaction, for a reason other than a cancel.
    case purchaseIncomplete
}

/// Everything a purchase screen shows, and the one value an app persists (`purchased`).
public struct UnlockState: Equatable, Sendable {
    /// A verified purchase is known: from StoreKit or, until StoreKit says otherwise, the app's last verified value.
    /// The app stores this value and passes it back as `lastVerified` at the next start.
    public var purchased: Bool

    /// The localised price of the product (`Product.displayPrice`), kept while it loads again.
    public var price: String?

    public var loadingPrice = false

    /// Why there is no price; nil once a price is known.
    public var priceProblem: PriceProblem?

    /// A purchase waits for approval (Ask to Buy) or a payment; buying again is blocked meanwhile.
    public var pending = false

    /// The App Store's purchase sheet is open or a restore runs.
    public var busy = false

    /// Purchase and restore feedback, until the app clears it.
    public var message: UnlockMessage?

    public init(purchased: Bool) {
        self.purchased = purchased
    }

    /// Whether a buy button is enabled.
    public var canBuy: Bool {
        UnlockPolicy.canBuy(
            hasPrice: price != nil,
            busy: busy,
            pending: pending,
            purchased: purchased,
            purchasesAllowed: priceProblem != .purchasesNotAllowed
        )
    }
}
