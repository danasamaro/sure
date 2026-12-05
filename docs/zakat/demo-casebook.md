# Zakat demo casebook

The preview uses the existing calculator and mock inputs. Its scope is the
team's draft Shafi'i policy, a Palestine calendar scenario, and ILS assessment.
Enable Preview Features under Settings → Preferences, then open Zakat at
`/zakat`. Choose a scenario and click Show assessment.

| Scenario | Hand-checked result or reason |
| --- | --- |
| Completed, USD and ILS | USD 10,000 × 3.60 plus ILS 4,000 = ILS 40,000. Due ILS 1,000. |
| Just below Nisab | ILS 30,799 is below ILS 30,800. Due zero. |
| Exactly at Nisab | ILS 30,800 × 2.5% = ILS 770 after Hawl. |
| Hawl in progress | Above threshold, assessment day precedes anniversary. Due zero. |
| Hawl interrupted | Falls to ILS 20,000 on day 4 and recovers on day 5. Hawl restarts on day 5. |
| Internal transfer | Confirmed same-day ILS 1,000 debit and credit within the owner's scope. Wealth stays ILS 40,000. |
| New money | Separate ILS 1,000 inflow during the Hawl requires review. |
| Pending transfer | Counterpart confirmation is missing. Due remains undetermined. |
| Missing FX | USD → ILS rate unavailable for the assessment date. Due remains undetermined. |
| Missing balance day | Continuity is undetermined. |
| Missing calendar boundaries | The anniversary is undetermined. |
| Unknown ownership | Eligible share is undetermined. |
| Unsupported asset | A crypto holding requires classification review. |
| Day 30 | The anniversary month has 29 days. The date policy needs review. |

## Sources and inputs for production integration

- [Palestinian Fatwa Council decision 1-235](https://www.darifta.ps/majles/show.php?id=481#page=1) reports JOD 7,000 for 1447 AH / 2026. The preview uses the same nominal amount in a synthetic record without representing an official effective interval. Its example JOD → ILS rate of 4.40 gives ILS 30,800.
- [Palestine Monetary Authority historical exchange rates](https://www.pma.ps/currency-exchange-rates) are a reference to evaluate for historical coverage and the published quote convention. The application converter continues to read exact-date stored Sure rates. The preview's USD rate of 3.60 and JOD rate of 4.40 are synthetic.
- [Palestinian Dar al-Ifta calendar announcement example](https://www.darifta.ps/news/shownew.php?title=%D8%B9%D9%8A%D8%AF+%D8%A7%D9%84%D8%A3%D8%B6%D8%AD%D9%89+%D8%A7%D9%84%D9%85%D8%A8%D8%A7%D8%B1%D9%83+%D9%8A%D9%88%D9%85+%D8%A7%D9%84%D8%A3%D8%B1%D8%A8%D8%B9%D8%A7%D8%A1+27-5-2026) establishes one official month boundary. A confirmed real assessment requires verified boundaries for both relevant months and their successors. All date records in the preview are synthetic.
- A real assessment needs approved rules and policies, confirmed ownership and classifications, and a trusted adapter for complete dated balances and thresholds. The preview does not write assessments, edit assets, or call external providers. No real financial data or policy approvals are seeded.

## Tests

The demo scenario tests check the results above. The Rails integration
suite includes a real PostgreSQL Transfer fixture and checks that changing a
confirmed transfer to pending changes the assessment to undetermined.

```sh
ruby test/services/zakat/demo_assessment_test.rb
bin/rails test test/controllers/zakat_controller_test.rb test/services/zakat/assessment_runner_test.rb
```
