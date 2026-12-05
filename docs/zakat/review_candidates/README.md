# Evidence and valuation candidates (not approvals)

This patch does not change the existing payable engine, production data, classification rules, or database schema. It adds an independent, read-only advanced valuation proposal service and CLI, a draft FX conversion generator, and source catalog. No candidate is automatically consumed by AssessmentRunner.

## Source findings

- Palestine Higher Fatwa Council decision 1-235, 2026-02-12: JOD 7,000 announced for 1447/2026, using an 85g fine-gold benchmark and allowing adjustment as gold changes. The effective interval and applicability to 2026-12-04 remain unverified. Do not import it as open-ended.
- IIFA resolutions 28 and 121 distinguish trading shares, underlying zakatable assets, and investment income. Do not count a whole brokerage or retirement balance without the relevant evidence or double-count company-paid Zakat. The IIFA resolutions are research sources, not automatic approval of the Shafi'i implementation.
- Resolution 143 distinguishes restricted investment accounts, retirement benefits and savings rights. Retirement cash illustration requires documented full ownership and a verified cash component; it does not decide a pension's ruling.
- Resolution 237 calls for further research on cryptocurrency. The crypto market-value method is only a hypothetical illustration.
- Official Palestine Monetary Authority rates and the published Dar al-Ifta calendar are candidate sources; no actual date-specific FX or observed Hijri month starts were verified in this patch.

## Advanced valuation CLI

Run from repo root: `ruby bin/zakat-advanced-preview.rb docs/zakat/review_candidates/advanced-preview-example.json`. The example is synthetic. For real candidate valuations use a private JSON outside git, with `method` and `inputs`. Common fields: ownership_percent, currency, valuation_date, source. All amounts decimal strings. Source should identify the dated valuation. Required method fields:

| Method | Additional evidence |
|---|---|
| physical_gold | net_metal_grams (exclude stones), karat, fine_gold_price_per_gram |
| trade_shares | market_value, trade_intent_at_acquisition, market_value_verified, no_duplicate_valuation, company_zakat_not_paid |
| trade_property / trade_vehicle | market_value, trade_intent_at_acquisition, market_value_verified, no_duplicate_valuation |
| long_term_shares / investment_fund | attributable_zakatable_assets (before personal ownership share), underlying_assets_verified, company_zakat_not_paid, no_duplicate_valuation |
| retirement_cash | owned_cash_before_share, complete_ownership_verified, cash_component_verified, no_duplicate_valuation |
| crypto_market_value | market_value, ownership_verified, market_value_verified, no_duplicate_valuation |

Confirmation fields must be JSON boolean true, not strings. This tool does not calculate Nisab/Hawl or Zakat due; output `zakat_due` is always null. It does not save to Sure or combine with existing estimates. Gold fine weight is shown for later threshold review; no blanket independent gold threshold or aggregation is assumed. Silver, rental income, receivables, long-term dividend-only scenarios and full retirement treatment remain unsupported by this tool.

## FX review

Fill a private copy of fx-template.csv with dated representative rates expressed as ILS per ONE unit of each currency, all from the same source and fixing for each date. Do not substitute today's quotes or forward-fill holidays. `ruby bin/zakat-fx-candidates.rb private.csv > private-fx.json` generates directed cross rates; missing currencies remain missing. These are draft and rejected by ReviewedInputs until legitimately reviewed. Verify source, fixing, conversion method, and policy, including non-publication days. No automated download or approval is performed.

## Production sign-off

Use `bin/rails zakat:readiness`, then obtain actual reviewer approval for the matching rule digest, approved policy validity, dated Nisab records, reviewed FX and official month starts. Import reviewed rule/policy/Nisab through the existing operator task only after approval; configure the reviewed inputs file privately in the web service. Export private Hawl review candidates via `zakat:review_packet`; require complete history and acquisition review. Never fabricate historical balances or approvals. Review packet contains private financial data, do not commit it. Full advanced asset integration still requires evidence schema, historical snapshots and approved aggregation/Hawl rules. No claims of complete production compliance.

## Checks

`ruby test/services/zakat/advanced_valuation_test.rb` and `ruby bin/zakat-demo.rb`. Run full Rails integration tests on isolated `sure_zakat_test` after confirming DB name. The new CLI does not require Rails.
