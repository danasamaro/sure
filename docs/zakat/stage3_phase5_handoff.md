# Stage 3 Phase 5 patch and release gate

Apply on top of both prior patches. Existing manually edited tests are deliberately not overwritten. No migrations. No approved production input is supplied.

## Changes
- Existing inverse button text token, mobile horizontally scrollable navigation, uppercase currency labels, readable madhhab names.
- Conservative account-type and purpose compatibility enforced at save and assessment snapshot. Existing inconsistent rows become unresolved, not rewritten; users can save Needs review. Unsupported investments/crypto remain unresolved. Personal house/car/jewelry require explicit personal-use purpose; gold requires investment/savings. The compatibility policy is a UI/data-safety decision, not a religious ruling. Historical account types are not versioned.
- Conditional jewelry control via Stimulus, same mapping passed to client. Backend rejects irrelevant checkbox values on confirmed kinds.
- Dashboard shows stored requirements, Nisab evidence and per-asset currency rates. No fabricated result or progress. Suppress estimates for unresolved approval/history conditions in new assessments. Historical rows are unchanged.
- Import transaction uses a savepoint when nested; review evidence still needs external retained manifest. No automatic approvals.

## Apply/test
Use the same local compose override and verify `SELECT current_database()` is `sure_zakat_test` with RAILS_ENV=test and POSTGRES_DB=sure_zakat_test before running tests. Do not use production for tests. Run `bin/rails test test/controllers/zakat_controller_test.rb test/controllers/zakat_phase5_test.rb test/services/zakat test/models/zakat test/zakat` in the isolated environment. Run full `bin/rails test` only in isolated environment (may be lengthy). Browser: test dark/light buttons, mobile scroll navigation, settings and invalid options, vehicle cash rejection, jewelry visibility, needs-review save, preview/clear, dashboard and historical assessment. Rebuild image before running.

If you added the earlier multi-currency test manually, its personal car fixture must use Vehicle.new, purpose: personal_use, not Depository.new. Otherwise the new safety gate correctly rejects it. Do not weaken that gate. Existing assessment_runner fixture expectation unknown_crossing_date and controller input_digest 64 hex characters must remain as already fixed locally.

## Unresolved release gates
- Human fiqh review of Shafi'i rules, newly acquired wealth, gold benchmark, jewelry, aggregation and anniversary policy; no fabricated approval. Review sources in shafii_rules.md.
- Verified Nisab values with dates, actual calendar announcements, exchange-rate provenance, operator review manifest. No production data has been provided. Existing import cannot promote existing drafts automatically; do not overwrite historically referenced records.
- Acquisition lots and historical closed/deleted accounts cannot be reconstructed from end-of-day balances alone. Current provider intentionally returns unknown acquisition and uses currently accessible accounts. Do not infer no acquisitions from a flat balance. Full financial completion remains blocked by these gaps.
- Rails, browser, real DB integration, full regression and mobile visual checks must be run on user's Docker environment. Do not mark Stage 3 complete or move to Stage 4 before release gates are accepted. Commit only after tests and review; push from user's machine.
