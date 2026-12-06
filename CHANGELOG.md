# Changelog

## Unreleased

- `TearoomUnlock`: a declined Ask to Buy no longer locks the buy button until the app restarts. `refresh()` (every
  return to the foreground, a purchase screen that opens) ends a wait it found and that is still without a purchase,
  and clears the "pending" message with it; an approval that comes later still unlocks. Restore while a purchase waits
  reports `pending` instead of `notFound`, as the Android kit does (REV-6 KT3, ADR-0002 clarified).

## v0.2.0 · 4 December 2026

- `TearoomReview`: the rating rule of every app (`ReviewPolicy`, `ReviewRecord`, `ReviewPolicy.day(of:calendar:)`),
  moved from Dahlia's `ReviewPolicy` with its tests and unchanged thresholds (Weatherfold WP-5 finding 7, ADR-0005).
  Stored records of the earlier copies decode unchanged.
- `TearoomUnlock` unchanged. The test of a declined Ask to Buy is an expected, non-strict failure: StoreKitTest passes
  the declined request on as a verified entitlement, the App Store creates no transaction (Weatherfold WP-9b
  finding 2, KIT-1).
- ADR-0001 to 0004 accepted; apps pin a tag with `exactVersion` (ADR-0001).

## v0.1.0 · 3 December 2026

- `TearoomUnlock`: one permanent one-time purchase through StoreKit 2, moved from Dahlia's `ProStore` and
  `ProPolicy` (Dahlia IOS-9, QA-8) with the product ID passed in, storage left to the app, a state stream, and the
  foreground check built in.
- Public at github.com/morja/tearoom-ios-kit under Apache-2.0.
