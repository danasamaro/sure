# Final readiness safeguards (0.3.0-draft)

Apply over the Stage 3 submission patch. This is not a complete or religiously approved Zakat implementation. No migrations, seed data, approvals or financial data changes are included.

- Physical investment gold is marked for review rather than treated as cash; weight, purity, valuation and applicable rules still need implementation/review.
- Hawl crossing requires reviewed account coverage even on the below-Nisab day.
- Authority policies must match the profile jurisdiction. Policy selection uses the family's valuation date.
- Malformed reviewed input arrays/objects fail closed.
- Operator tasks provide read-only diagnostics and draft evidence candidates. They do not approve data.

After rebuild, run `bin/rails zakat:readiness` in the web container. For a private review packet, set `ZAKAT_PROFILE_ID`, `ZAKAT_FROM` and `ZAKAT_TO` (ISO dates, at most 401 days), then run `bin/rails zakat:review_packet`. Output includes sensitive account data: do not commit or share publicly. Review candidates are not approvals and cannot be treated as such.

Two existing standalone tests are included with changed expectations for gold. Review git diff before applying if you edited them locally. Standalone tests were run separately from Rails; Rails integration, database and UI still require local verification. A new rule digest/version requires a new legitimate review; prior approval is not automatically carried forward.

Remaining: approved rule and aggregation policy, dated verified Nisab, FX and Hijri records, complete Hawl evidence, verified gold/stock/crypto/retirement methods and end-to-end tests.
