# tearoom-ios-kit – rules for agents

Small shared Swift libraries for Mathis' iPhone apps (tearoom.one family), one Swift package at the repository root
(ADR-0001), public at github.com/morja/tearoom-ios-kit under Apache-2.0. Apps include it through XcodeGen by URL and
tag. Decisions live in [docs/adr/](docs/adr/README.md); read them before changing behaviour.

## Libraries

- `TearoomUnlock` (0.2.1) – one permanent one-time purchase (a non-consumable) through StoreKit 2:
  `OneTimeUnlock` (the flow: updates from app start, finishing, the check on every return to the foreground,
  restore through `AppStore.sync()`, buy, price), `UnlockState` with `UnlockMessage` and `PriceProblem` (codes, no
  text), the pure rules in `UnlockPolicy`, `UnlockTransaction`. Storage, App Group, texts and widget rules are the
  app's (ADR-0002). ADR-0001 to 0004 accepted.
- `TearoomReview` (0.2.1) – when to ask for an App Store rating: `ReviewPolicy` and `ReviewRecord`, pure, the one
  rule of every app (ADR-0005). Storage, the prompt and the review row are the app's.

## Rules

1. No user-facing text. The library exposes codes; apps map them to their own strings.
2. No app-specific values (product IDs, file names, App Group IDs, keys); everything comes in from the app.
3. No storage of its own: the app passes `lastVerified` in and persists `state.purchased`.
4. No external packages, no SwiftUI or UIKit beyond the foreground notification. iOS 26; macOS only for `swift test`.
5. Approval needed for new libraries, new dependencies and any deviation from an ADR. Stop rule: record the question
   in `docs/APPROVALS.md` and continue elsewhere.
6. Behaviour changes need a test: a rule in `UnlockPolicyTests` or `ReviewPolicyTests`, the flow at the StoreKit boundary in
   `OneTimeUnlockTests` or `FamilySharingTests` (StoreKitTest, hosted in `TestHost/`, ADR-0004). The family seam
   (`EntitlementReading`) stays internal (ADR-0003).
7. Every change that alters the API or behaviour gets a tag (`vMAJOR.MINOR.PATCH`, ADR-0001) and a line in
   `CHANGELOG.md`; the version in this file's library list follows the tag. Every app on the kit must still pass its
   own checks afterwards.
8. Never log transaction IDs, receipts or signatures.
9. Simulators: never boot one without a window (global rule); `scripts/check-full` only uses a booted one.

## Checks

- `scripts/check` – build and the pure rules (unlock and review) on the Mac (`swift test`), in the Git hook.
- `scripts/check-full` – the above plus the StoreKit flow tests on a booted iOS simulator, before every tag.

Committing, merging and pushing follow the global rules. The repository is public: a pushed tag is a release that
apps resolve, so tags are pushed only after `scripts/check-full` is green.
