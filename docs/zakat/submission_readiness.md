# Stage 3 submission readiness — final patch handoff

Apply after `zakat-stage3-detailed-calculation.zip`. This is a patch against the cumulative uploaded snapshot and patches, not a fresh checkout of the team's local working tree. No migrations, production seeds, secrets or fake approvals. No manually edited existing test file is replaced. Review Git changes before committing.

## New functionality

- For eligible exact-date balances blocked by a missing conversion/aggregation policy, show original-currency group totals in the stored assessment. Do not add them to the converted subtotal or infer Nisab satisfaction. Largest-remainder allocation reconciles displayed estimates to each separate group total. Older assessments remain unchanged.
- If a reviewed threshold is supplied and independently valid, display its value even when some assets cannot be valued; `nisab_met` remains unknown and final due remains absent. Missing or invalid threshold conversion remains a blocker.
- Open the confirmed current-account breakdown by default and label excluded liabilities and exempt assets distinctly. Unknown balances are not treated as zero.
- The hypothetical preview no longer assumes unresolved vehicles or property, or a saved personal-use purpose, to be investments. Confirm actual use instead. This intentionally changes the previous hypothetical total: the $350,000 residence is no longer included merely because it was saved as an ambiguous investment property. For the pasted revision 9 data (unchanged balances), hypothetical USD wealth becomes $694,287.63 and its 2.5% estimate $17,357.19. Confirmed USD and EUR estimates remain $5,415.90 and €744.33. These are illustrations only.
- `bin/zakat-demo.rb` executes the actual calculator on a fully synthetic, fixed scenario. It has no database or network access, writes nothing, accepts no inputs, and checks a completed result of 1,529 ILS plus an incomplete result with an unsupported asset. This is an engine demonstration, not a Rails end-to-end proof.

## Official data research (not production approval)

Palestinian Higher Fatwa Council decision dated 12 February 2026, reported on the official news page on 23 February 2026: published monetary Nisab estimate of 7,000 JOD, using average 24-karat gold price and 85 grams. The decision explicitly allows adjustment for changes in gold prices at other payment dates. Do not apply this value to December 2026 or an entire historical Hawl without confirming the applicable policy and threshold for each date.

Official source: https://www.darifta.ps/news/shownew.php?title=%EF%BB%BF%D9%85%D9%82%D8%A7%D8%AF%D9%8A%D8%B1+%D8%B5%D8%AF%D9%82%D8%A9+%D8%A7%D9%84%D9%81%D8%B7%D8%B1%D8%8C+%D9%88%D9%81%D8%AF%D9%8A%D8%A9+%D8%A7%D9%84%D8%B5%D9%88%D9%85%D8%8C+%D9%88%D9%86%D8%B5%D8%A7%D8%A8+%D8%B2%D9%83%D8%A7%D8%A9+%D8%A7%D9%84%D9%85%D8%A7%D9%84+%D9%84%D9%87%D8%B0%D8%A7+%D8%A7%D9%84%D8%B9%D8%A7%D9%85+1447%D9%87%D9%80%2F2026%D9%85

Decision: https://www.darifta.ps/majles/show.php?id=481

Jordan Iftaa fatwa 4318 (cash savings, 85g pure gold, lunar year, rate 2.5%, debt treatment): https://www.aliftaa.jo/brief-fatwa-english/4318/CatQuestionEn.aspx?Id=146

See `shafii_rules.md` and `detailed_calculation_handoff.md` for remaining research and operator input requirements. These sources do not establish blanket approval of the app, of crypto, retirement, stock funds, or all jewelry. No official dates/rates/approvals are fabricated or installed.

## Submission scope and limitations

Working feature: a transparent draft Shafi'i calculation engine for supported cash/depository assets, selected exemptions and payable liabilities, partial and hypothetical estimates, account classification/ownership, revisions and source-aware inputs. Real final Zakat remains conditional on a reviewed rule version, applicable verified Nisab, complete historical evidence and reviewed aggregation/exchange rates. Unsupported categories remain unresolved rather than zero. Gold-specific weight/purity, separately acquired wealth lots, closed/deleted account coverage, intraday history, official Hijri data and full production fiqh approval remain open. The reviewed per-day attestation workflow is not automatic transaction reconstruction. Do not advertise full asset coverage or religious certification. Do not present the synthetic demo as a production calculation.

## Windows installation and validation

1. Back up or commit current work as a checkpoint; apply only files in this patch. Review `git diff` and `git diff --check`.
2. Build and start: `docker compose -f compose.yml -f compose.zakat-local.yml build`, then `docker compose -f compose.yml -f compose.zakat-local.yml up -d`.
3. Run demo: `docker compose -f compose.yml -f compose.zakat-local.yml exec web ruby bin/zakat-demo.rb`. This only calculates synthetic values in memory.
4. Verify actual isolated database: `docker compose -f compose.yml -f compose.zakat-local.yml exec -e RAILS_ENV=test -e POSTGRES_DB=sure_zakat_test web bin/rails runner "puts Rails.env; puts ActiveRecord::Base.connection.select_value('SELECT current_database()')"`. Must report test / sure_zakat_test. Never reset production.
5. Run new standalone test: `docker compose -f compose.yml -f compose.zakat-local.yml exec web bundle exec ruby test/services/zakat/submission_readiness_test.rb`.
6. Run all Zakat controller/service tests and regression suite in isolated test DB. Do not treat older manually added tests as passed without executing them. If fixtures fail, inspect real method signatures/constraints and fix test setup without weakening production safeguards.
7. Open Zakat, Calculate Today, verify confirmed estimate and exact-date original-currency groups. Check exempt labels and property exclusion in hypothetical preview, and Clear Preview. Test mobile and light/dark modes.
8. If base currency is USD and a valid exact-date USD balance is available, it can be counted without an FX policy; this does not resolve other currencies or authorize final due. Never create fake historical balances.
9. Commit and push only after checking changes, tests and sensitive files. External reviewer must approve production inputs via documented workflow before a real final assessment can be trusted.

## Executed validation

Standalone Ruby suite from `test/services/zakat` and `test/zakat` (files requiring minitest/autorun): 76 runs, 355 assertions, 0 failures, 0 errors, 0 skips. Six new tests: 28 assertions. Demo executed successfully. Rails/PostgreSQL/Docker runtime unavailable here; controller integration, browser, regression, and the user's manually added local tests were not executed. Final sign-off remains pending.
