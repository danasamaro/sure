# Stage 3 — Repository Review & Status

Reviewed from `sure-zakat-review.zip` (branch snapshot of 2026-12-04). No Ruby runtime was available
during this review: **no test was executed.** All new code is unverified until run (see commands below).

## Stage 1 / Stage 2 actual status
| Item | Finding |
|---|---|
| 9 tables | Present in `db/migrate/20261204203000_create_zakat_foundations.rb` and `db/schema.rb` with strong constraints (exclusion ranges, check constraints, composite family FKs). |
| ActiveRecord models | **No `app/models/zakat_*.rb`.** Tables are wrapped by nested classes in `Zakat::AssessmentRunner` (`Profile`, `Asset`, `Ownership`, `Version`, `Policy`, `Nisab`, `Assessment`, `Item`, `Event`). Reused as-is. |
| Engine | `Calculator`, `NisabCalculator`, `HawlCalculator`, `OfficialHijriCalendar`, `CurrencyConverter`, `AssessmentRunner`, `Rules::Shafii`, `RuleClassifier` exist and are coherent. `AssetClassifier` (Stage 1) and `RuleClassifier` (Stage 2) remain distinct. |
| Controller/views | `zakat_controller.rb`, all `app/views/zakat/*` and 7 test files were **0-byte placeholders**. Routes/sidebar: absent. |
| Currencies | Stage 1 only validates ISO shape; the engine's usable list is `CurrencyConverter::MINOR_UNITS` (ILS, JOD, USD). UI lists Sure's `Money::Currency` set and marks others "Coming soon". |
| Docs | `docs/zakat/shafii_rules.md` etc. exist; rule version is `0.1.0-draft`. |

## Blocking gaps in Stage 2 (documented, not hidden)
1. **No approved data is seeded.** `AssessmentRunner#approvals` requires `zakat_rule_versions.status='approved'` with matching
   `artifact_digest`, an approved policy and a verified `zakat_nisabs` row. Until the team reviews and inserts these, every
   assessment is saved `incomplete` (`unapproved_rules`). Approval is a human/fiqh decision, so it is NOT automated here.
2. **No Hawl history adapter.** The runner's block (`yield profile.id, date, currency`) supplying daily wealth history has no
   implementation. Wealth ≥ Nisab therefore ends as `incomplete_daily_history`; below Nisab → "Not due" works.
3. **No official Hijri month-start data** (`month_starts: []`), so Hawl anniversaries cannot be confirmed.
4. **No aggregation policy** for cross-currency sums → mixed-currency assets give `aggregation_policy_required`.
5. `purpose` is stored but the engine classifies by `kind` only.
6. Mobile bottom bar already holds 5 items; Zakat is `desktop_only` in the nav (page itself is responsive; reach it by URL on mobile).

## Changes made
- New: `Zakat::Capabilities`, `Zakat::ProfileSettings`, `Zakat::AssetOverview`, `Zakat::AssessmentPresenter`, `ZakatHelper`.
- `ZakatController` + 7 views; routes; sidebar item; locale key.
- Stage 2 touch: `Rules::Shafii::KINDS` constant added (no behavior change).
- Tests: `test/controllers/zakat_controller_test.rb`, `test/services/zakat/capabilities_test.rb`.
- `compose.zakat-local.yml` to run local code in Docker.
