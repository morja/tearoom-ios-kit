# ADR-0003 · Family Sharing tested through a seam on top of StoreKitTest

Status: accepted, 4 December 2026 (Weatherfold WP-9b ran without a change to the package, the condition of WP-9a F2; the
declined Ask to Buy is StoreKitTest's, KIT-1). Proposed 3 December 2026.

## Context

IOS-1 asks for StoreKitTest cases for Family Sharing: a share that unlocks, its revocation, and an own purchase
surviving the loss of a share. StoreKitTest cannot produce a family-shared transaction: `SKTestSession` (Xcode 27.2
headers) has refunds, Ask to Buy and simulated errors, but no ownership type, and the configuration file has only
`familyShareable` on the product. Dahlia covered these cases with rule tests only (Dahlia QA-8 case 8).

## Decision

- `OneTimeUnlock` reads entitlements through an internal protocol `EntitlementReading`; the live reader asks StoreKit.
  Apps cannot replace it (internal, not public).
- The tests wrap the live reader with `FamilyReader`, which adds a family member's verified purchase to StoreKit's
  entitlements and, once taken back, reports the revoked transaction as the latest one. Its updates go through the
  same internal entry as StoreKit's (`receive(_:finish:)`).
- Everything else in these tests is the real StoreKitTest session: the own purchase that survives is bought there.

## Consequences

- The family cases test the flow's handling of shared and revoked transactions, not StoreKit's delivery of them.
  A real share and its revocation stay a step for the app on Apple's servers (sandbox if it offers families,
  otherwise TestFlight or the first release), as Weatherfold IOS-1 section 6 lists.
- The seam is a test seam only; it must not grow public API.
