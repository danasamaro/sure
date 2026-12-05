# Reference FX and advanced valuation integration

Install over the previously applied evidence-valuation patch. No migration, seeding, database reset or production approval is performed.

## What is integrated

- The dashboard and assessment current-balance preview expose **Fetch latest official reference FX**. This is an opt-in GET request with a ten-minute server cache, short network timeouts and failure isolation. It reads the Bank of Israel representative fixing API. It sends no account data to the source. All five currencies must come from one fixing, and all rates must be positive and finite. An as-of date before the published fixing or more than three calendar days after it is rejected. This conservative freshness limit is a preview policy, not an official holiday calendar. A newer fixing is never substituted for a historical date. Prices are not transaction quotes.
- The converted wealth and 2.5% estimate are displayed separately from original-currency and historical figures. They use the profile base currency; JOD uses three decimal places. They are not added to stored assessments and are not payable Zakat. For PS, the February 2026 published Nisab announcement is displayed as a reference, with a warning that applicability on the assessment date has not been reviewed.
- Assets & ownership contains a read-only advanced calculation form on compatible account types. It uses the actual account currency and saved confirmed ownership. The user supplies the valuation evidence. It displays a method, owned value and illustrative 2.5%. Inputs are not saved and outputs are not fed into payable assessments. This is deliberately not a religious approval. Physical gold requires net metal weight, purity and fine-gold price; trade goods require evidence of acquisition intent; long-term shares/funds use attributable eligible assets; retirement uses the verified cash component; crypto remains hypothetical. No double-counted totals are produced.
- `ruby bin/zakat-fetch-reference-fx.rb` exports draft, directed rates from the official API for review. This command neither writes to the DB nor approves anything.

## Source observation

Official API: https://www.boi.org.il/PublicApi/GetExchangeRates
Official publication: https://www.boi.org.il/en/economic-roles/financial-markets/exchange-rates/
As checked on 2026-12-05, the most recent published fixing was 2026-12-04T10:22:05.3445984Z. ILS per unit: USD 3.2910, JOD 4.6423, EUR 3.5587, GBP 4.2617. This observation is not a perpetual fallback. The code requests a new fixing, not these hardcoded values. Using sample current confirmed balances USD 216636.06 and EUR 29773 gives ILS 818902.44856 and ILS 20472.56 at 2.5%, before eligibility verification.

Nisab source: https://www.darifta.ps/majles/show.php?id=481 (decision 1-235, 12 February 2026, announced JOD 7000). Its applicability to a later valuation date is not assumed.

## Remaining gates and integration tests

Production payable results still require a genuinely reviewed rule version, applicable Nisab policy and record, reviewed exact-date conversion and aggregation policy, complete dated balance/acquisition evidence and official Hijri month starts. Advanced inputs are not persisted or consumed by payable calculations. Do not change draft status to approved merely for the demo. See `docs/zakat/review_candidates/README.md` and `zakat:readiness` for the existing operator review flow.

From the local project, rebuild and run Docker. Open /zakat, click Fetch latest official reference FX; select ILS in Settings for the above example. If the network fails, original-currency estimates should remain. Open /zakat/assets, expand Advanced valuation on an investment or jewelry account, enter evidence and calculate. Confirm existing classification/ownership remains unchanged. Run the isolated demo and Rails integration tests with RAILS_ENV=test and POSTGRES_DB=sure_zakat_test after checking the actual database name. No Rails integration or live HTTP request from the execution container has been verified here. API response schema and observed values were verified from the public source via web; parser tests use a fixture.
