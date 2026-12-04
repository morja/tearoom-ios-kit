# ADR-0004 · Rules on the Mac, the StoreKit flow in the iOS simulator

Status: accepted, 4 December 2026 (Weatherfold WP-9b ran without a change to the package, the condition of WP-9a F2; the
declined Ask to Buy is StoreKitTest's, KIT-1). Proposed 3 December 2026.

## Context

StoreKitTest needs an app process around it. Tried on 3 December 2026 with Xcode 27.2: `swift test` on the Mac and
`xcodebuild test` with the package's own scheme on an iOS simulator both hang at the first `SKTestSession` call.
Dahlia's store tests are hosted in the Dahlia app for the same reason (Dahlia IOS-9).

## Decision

- `scripts/check` (fast, Git hook): `swift build` and `swift test` on the Mac, which run the pure rules
  (`UnlockPolicyTests`). The package declares macOS 26 only for this.
- `scripts/check-full` (before a tag): `scripts/check`, then the StoreKit flow tests on an iOS simulator, hosted in
  an empty app: `TestHost/project.yml` (XcodeGen, the `.xcodeproj` is generated and not kept) builds the app
  `UnlockTestHost` and the test bundle `UnlockFlowTests` from the package's own test folder.
- The flow test files sit next to the rule tests but compile only where `SWIFT_PACKAGE` is unset and the platform is
  iOS (`#if os(iOS) && !SWIFT_PACKAGE`), so the package scheme never reaches a hanging session.
- The script takes a simulator that is already booted and not used by another test run (or one given as
  `SIMULATOR=<udid>`), and never boots one itself (the global simulator rule).

## Consequences

- A change to the flow is only checked by `scripts/check-full`, which needs a booted simulator.
- An app that uses the kit does not run these tests; it runs its own purchase checks against its own
  configuration (Weatherfold IOS-1 section 6).
