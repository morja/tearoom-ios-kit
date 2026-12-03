# ADR-0001 · A separate repository for the iPhone apps' shared Swift code

Status: the repository and its purpose accepted, 23 November 2026 (user decision, Mathis: "Alle Empfehlungen" on
Weatherfold IOS-1, F7 a and approval A6). The details below (layout, versioning, how apps include it) proposed,
3 December 2026.

## Context

Dahlia ships on the iPhone with a StoreKit 2 one-time Pro purchase (`ProStore`, `ProPolicy`, Dahlia IOS-9, QA-8).
Weatherfold gets an iPhone app with the same purchase (Weatherfold IOS-1 section 6). A second copy of the
verification and reconciliation rules would drift; `tearoom-android-kit` does not fit by name (IOS-1, F7 c).

## Decision

- Shared Swift code of the tearoom.one iPhone apps lives in `~/Work/Projects/apps/tearoom-ios-kit`. It starts with
  one library, `TearoomUnlock` (ADR-0002); others join only with approval.
- The repository is one Swift package, `Package.swift` at the root, so a Git URL resolves it without a subpath.
  No external packages.
- iOS 26 is the target, as in Dahlia and Weatherfold (IOS-1, F2 a). macOS 26 is declared only so `swift test` runs
  the pure rules on the Mac (ADR-0004).
- Versions are Git tags `vMAJOR.MINOR.PATCH`, semantic: before 1.0 a minor step may change the API, a patch never.
  The first is `v0.1.0`. Every tag gets a line in `CHANGELOG.md`.
- Apps include it through XcodeGen. Until the repository has a remote, as a local package next to the app's
  repository (`path: ../../tearoom-ios-kit` from an app's `ios/` folder, as `tearoom-android-kit` is found for
  Gradle). With a remote, as `url:` with `from:` a tag, so a fresh checkout of the app resolves it alone.
- No remote yet: where it is hosted (public like `tearoom-android-kit`, or private) is Mathis' decision.

## Consequences

- With a local path, an app builds against whatever is checked out here, not against a tag. Before an app release,
  run the app's checks and note the kit commit or tag in the app's release notes, as for the Android kit.
- Dahlia keeps its own `ProStore` and `ProPolicy` until it switches in a separate change (README, "Switching Dahlia").
- `tearoom-android-kit` keeps its Swift package `apple/TearoomLooks` (its ADR-0012); whether it moves here is a later
  decision.
