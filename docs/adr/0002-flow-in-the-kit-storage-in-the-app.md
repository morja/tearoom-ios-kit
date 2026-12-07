# ADR-0002 · `TearoomUnlock`: the purchase flow in the kit, storage, text and widgets in the app

Status: accepted, 4 December 2026 (Weatherfold WP-9b ran without a change to the package, the condition of WP-9a F2; the
declined Ask to Buy is StoreKitTest's, KIT-1). Proposed 3 December 2026 (scope from Weatherfold IOS-1 section 6, F7 a
and IOS-2 point 17; names and the split below chosen in WP-9a).

## Context

IOS-1 asks for a narrow package: Dahlia's verification and reconciliation rules with their tests, the product ID
passed in, storage, App Group, texts and widget rules in the app. The rules alone (`ProPolicy`) are not enough to
share: the parts that went wrong or needed review in Dahlia were in the flow around them (listening from app start,
finishing, the race between a check and a grant, a revocation arriving while StoreKit's entitlement list lags).

## Decision

- Library `TearoomUnlock`, named after `tearoom-android-kit`'s `:unlock` module, with the same names where they mean
  the same: `OneTimeUnlock` (the flow), `UnlockPolicy` (the pure rules), `UnlockState`, `UnlockMessage`,
  `PriceProblem`.
- The kit owns the flow, moved from Dahlia's `ProStore`:
  - only a verified transaction of the product unlocks; others are ignored and not finished;
  - `start()` listens to `Transaction.updates` before anything else, finishes unfinished transactions, then reads the
    entitlement and loads the price;
  - every return to the foreground reads the entitlement again: the kit observes
    `UIApplication.willEnterForegroundNotification` itself (not `didBecomeActive`, which also fires after every
    closed system sheet), so an app cannot forget it; `refresh()` is public for a purchase screen that opens;
  - restore is explicit through `AppStore.sync()`; a sync that went through without a purchase removes it, one that
    failed changes nothing, and so does one whose entitlement fails Apple's signature check (it reports
    `storeUnreachable`; added 7 December 2026, REV-6);
  - checks run one after another, so an older check never overwrites a newer one's answer, and a new App Store region
    loads the price again (added 7 December 2026, REV-6);
  - Ask to Buy and other pending purchases set `pending` until a grant arrives (as in Dahlia: no StoreKit API says
    that a request was declined)
    a declined request stays pending until the next check (`refresh()`: every return to the foreground and a purchase
    screen that opens; added 6 December 2026, REV-6 KT3: before, only a restart cleared it), and a restore meanwhile
    reports `pending`, not `notFound`, as the Android kit does; StoreKitTest's habit of passing a declined request on as a
    verified entitlement is not worked around, because the App Store creates no transaction for it (KIT-1);
  - a refund or a family share taken back removes the purchase, unless another valid entitlement remains;
  - offline, and while StoreKit knows nothing, the last verified state stays.
- The app owns storage and passes the last verified value in: `OneTimeUnlock(productID:lastVerified:)`. It mirrors
  `state` (observable for SwiftUI, or `states()` as an `AsyncStream`) and writes `state.purchased` where it likes:
  a file, its App Group flag, followed by widget reloads.
- No text: messages and price problems are codes the app maps to its strings, as in the Android kit.
- The purchase sheet is passed in: `buy(using:)` defaults to `Product.purchase()`; a SwiftUI app passes
  `@Environment(\.purchase)`, a UIKit app `purchase(confirmIn:)`. The kit stays free of SwiftUI.
- A debug build that counts as Pro is the app's: `unlocked = state.purchased || debugPro`; the kit only knows
  verified purchases.

## Consequences

- An app writes its persistence and widget reloads once, from the stream, instead of at every place that changes
  the purchase.
- Behaviour changes need a case in `UnlockPolicyTests` or at the StoreKit boundary in `OneTimeUnlockTests` /
  `FamilySharingTests`.
- The StoreKit glue is tied to the main actor; the kit is not meant for widget extensions, which read the app's
  App Group flag.
