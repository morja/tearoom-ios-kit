# tearoom-ios-kit

Small shared Swift libraries for the tearoom.one iPhone apps. One Swift package, iOS 26, no external packages.
Apache License 2.0, see [LICENSE](LICENSE).

| Library | What it does |
|---|---|
| `TearoomUnlock` | One permanent one-time purchase (a non-consumable) through StoreKit 2 |

Decisions: [docs/adr/](docs/adr/README.md). Changes: [CHANGELOG.md](CHANGELOG.md). Rules for agents:
[AGENTS.md](AGENTS.md).

## TearoomUnlock

The verification and reconciliation rules that Dahlia's iPhone app ships with, as a package with the product ID passed
in (ADR-0002):

- Only a verified transaction of the product unlocks.
- `start()` listens to `Transaction.updates` from app start and finishes transactions.
- Every return to the foreground reads the entitlement again (the kit observes it; `refresh()` is public too).
- Restore asks the App Store explicitly through `AppStore.sync()`.
- Ask to Buy counts as pending.
- A refund or a revoked Family Sharing removes the purchase, unless another valid entitlement remains.
- Offline, the last verified state stays.
- `state` is observable, and `states()` is a stream the app can mirror.

Storage, App Group, texts and widget rules stay in the app.

### API

```swift
let unlock = OneTimeUnlock(productID: "one.tearoom.weatherfold.pro", lastVerified: storedValue)
unlock.start()                    // once at launch, before the first scene
unlock.state                      // UnlockState: purchased, price, priceProblem, pending, busy, message, canBuy
for await state in unlock.states() { … }   // mirror state.purchased to storage, App Group, widgets
await unlock.buy()                // or buy(using: { try await purchaseAction($0) }) in SwiftUI
await unlock.restore()            // "Restore purchase"
unlock.clearMessage()             // after showing the message
```

`UnlockMessage` and `PriceProblem` are codes; the app maps each to its own text.

In SwiftUI, the purchase sheet comes from the view that shows the button (`import StoreKit` for the key):

```swift
@Environment(\.purchase) private var purchase
// …
Button(unlock.state.price ?? "…") {
    Task { await unlock.buy(using: { try await purchase($0) }) }
}
.disabled(!unlock.state.canBuy)
```

### Including it in an app (XcodeGen)

```yaml
packages:
  TearoomIOSKit:
    url: https://github.com/morja/tearoom-ios-kit
    from: 0.1.0
targets:
  MyApp:
    dependencies:
      - package: TearoomIOSKit
        product: TearoomUnlock
```

To try an untagged change of the kit in an app, point the package at the local checkout for that run
(`path: ../../tearoom-ios-kit` from the app's `ios/` folder) and go back to the tag before committing the app.

### Mirroring the state

```swift
@MainActor
final class Pro {
    static let shared = Pro()
    let unlock = OneTimeUnlock(productID: "one.tearoom.weatherfold.pro", lastVerified: ProFile.load())

    func start() {
        unlock.start()
        Task {
            var last: Bool?
            for await state in unlock.states() where state.purchased != last {
                last = state.purchased
                ProFile.save(state.purchased)          // the app's storage
                AppGroup.setPro(state.purchased)       // the widgets' flag
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
}
```

A debug build that counts as Pro stays the app's: `unlocked = unlock.state.purchased || debugPro`.

## Switching Dahlia

Dahlia keeps its own `ProStore` and `ProPolicy` for now (ADR-0001). A separate change in Dahlia would:

- Add the package to `ios/Dahlia/project.yml` (as above) and let `ProStore` wrap one `OneTimeUnlock` with
  `one.tearoom.mandala.pro` and `lastVerified: ProCache.standard.load()`.
- Mirror `states()` into `ProCache` and the App Group flag `proUnlocked` (which also counts the debug test Pro).
- Map `UnlockMessage` and `PriceProblem` to `ProMessage` and `ProPriceProblem` (the cases match one to one), or use
  the kit's types directly; the `onMessage` routing reads the stream.
- Drop `resumed()` from the scene's return to the foreground (the kit checks on its own) and delete `ProPolicy.swift`.
- Keep its screenshot hooks (`showPriceForScreenshots`, `simulatePurchaseForScreenshots`) on Dahlia's side: the kit
  has no way to fake a price or a purchase, so the sheet would read a screenshot value before the kit's state.
- Move `DahliaStoreTests` to what is left: the mirroring into the cache and the flag. The StoreKit cases and the
  rules now run here; Dahlia's `Config/Dahlia.storekit` stays for the scheme's Run action.
- Dahlia's repository is public; with the kit's URL and tag, an outside clone resolves the package on its own.

## Checks

```bash
scripts/check
```

```bash
scripts/check-full
```

`scripts/check` builds and runs the pure rules on the Mac. `scripts/check-full` adds the StoreKit flow tests,
hosted in an empty app (`TestHost/`) on an already booted iOS simulator (ADR-0004).
