# ADR-0001 · A separate repository for the iPhone apps' shared Swift code

Status: the repository and its purpose accepted, 23 November 2026 (user decision, Mathis: "Alle Empfehlungen" on
Weatherfold IOS-1, F7 a and approval A6). Public hosting under Apache-2.0 accepted, 3 December 2026 (user decision,
Mathis: WP-9a, F1 a). The other details (layout, versioning) proposed, 3 December 2026; to be accepted once
Weatherfold's integration (WP-9b) runs without a change to the package (WP-9a, F2).

## Context

Dahlia ships on the iPhone with a StoreKit 2 one-time Pro purchase (`ProStore`, `ProPolicy`, Dahlia IOS-9, QA-8).
Weatherfold gets an iPhone app with the same purchase (Weatherfold IOS-1 section 6). A second copy of the
verification and reconciliation rules would drift; `tearoom-android-kit` does not fit by name (IOS-1, F7 c).

## Decision

- Shared Swift code of the tearoom.one iPhone apps lives in `~/Work/Projects/apps/tearoom-ios-kit`, public at
  github.com/morja/tearoom-ios-kit under Apache-2.0 since 3 December 2026, like `tearoom-android-kit`. It starts with
  one library, `TearoomUnlock` (ADR-0002); others join only with approval.
- The repository is one Swift package, `Package.swift` at the root, so a Git URL resolves it without a subpath.
  No external packages.
- iOS 26 is the target, as in Dahlia and Weatherfold (IOS-1, F2 a). macOS 26 is declared only so `swift test` runs
  the pure rules on the Mac (ADR-0004).
- Versions are Git tags `vMAJOR.MINOR.PATCH`, semantic: before 1.0 a minor step may change the API, a patch never.
  The first is `v0.1.0`. Every tag gets a line in `CHANGELOG.md`.
- Apps include it through XcodeGen as `url: https://github.com/morja/tearoom-ios-kit` with `from:` a tag, so a
  fresh checkout of the app resolves it alone; Dahlia's public repository too. While a change to the kit is tested
  in an app before it is tagged, the app may point at the local checkout (`path: ../../tearoom-ios-kit` from its
  `ios/` folder) and goes back to the tag before it is committed.

## Consequences

- An app builds against a tag, recorded in its `Package.resolved`; a kit change reaches an app only through a new
  tag. Before an app release, note the kit tag in the app's release notes.
- Dahlia keeps its own `ProStore` and `ProPolicy` until it switches in a separate change (README, "Switching Dahlia").
- `tearoom-android-kit` keeps its Swift package `apple/TearoomLooks` (its ADR-0012). Whether it moves here is decided
  when a second iPhone app needs it (user decision, Mathis, 3 December 2026: WP-9a, F3).
