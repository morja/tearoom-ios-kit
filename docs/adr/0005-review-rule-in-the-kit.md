# ADR-0005 · `TearoomReview`: the rating rule in the kit, the prompt in the app

Status: the move into the kit accepted, 4 December 2026 (user decision, Mathis: "und dann c", on Weatherfold WP-5
finding 7). Name and shape below proposed, 4 December 2026 (KIT-1).

## Context

Dahlia and Weatherfold ask for an App Store rating by the same rule (tearoom-android-kit ADR-0006): the first time
once the app was opened on 10 different days over at least 7, then after 90 days and 30 opening days, later after a
year and 30 opening days, never twice for one build. Weatherfold's `ReviewPolicy` was a copy of Dahlia's, line for
line, with the same thresholds (WP-5 finding 7).

## Decision

- A second library `TearoomReview`, separate from `TearoomUnlock`, so an app links only what it uses and the rule
  stays free of StoreKit.
- It holds the pure rule: `ReviewRecord` (what is remembered), `ReviewPolicy` (`opened`, `due`, `asked` and the
  thresholds as constants) and `ReviewPolicy.day(of:calendar:)`, the local calendar day as a number. The code and
  the test cases are Dahlia's; the thresholds are constants, not parameters, because every app uses the same rule.
- `ReviewRecord` keeps the property names of the earlier copies, so a record an app stored before the switch decodes
  unchanged.
- The app keeps the rest: where the record is stored, the build number, the calm moment, the call to
  `AppStore.requestReview(in:)`, the permanent "Rate the app" row with its App Store ID, and debug switches.

## Consequences

- A change of the rule is made once, here, with a case in `ReviewPolicyTests`, and reaches each app with a new tag.
- The tests are pure and run in `swift test` on the Mac (`scripts/check`), not in the test host.
- Should one app ever need other thresholds, they become parameters with today's values as defaults.
