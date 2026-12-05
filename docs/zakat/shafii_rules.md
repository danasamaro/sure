# Shafi'i rules — draft v0.1.0
Scope: ILS, JOD, USD; classification and rule configuration only. Not a fatwa or a complete assessment engine.

| ID | Rule | Implementation |
|---|---|---|
| SH-01 | Lunar-year rate 2.5% | rate |
| SH-02 | Gold benchmark 85 g pure gold | configurable policy assumption; not a universal Shafi'i currency rule |
| SH-03 | Complete lunar year | calendar flag only; calculation pending |
| SH-04 | Payable debt does not reduce zakatable wealth under the adopted Shafi'i position | debt_deductible? |
| SH-05 | Cash and bank savings potentially zakatable | classification only |
| SH-06 | Personal-use house/car exempt | explicit categories only |
| SH-07 | Investment gold potentially zakatable | classification only |
| SH-08 | Permissible customary personal jewelry exempt | requires explicit confirmation of permissibility and customary use; otherwise review |
| SH-09 | Assess beneficial ownership share | pending |
| SH-10 | Falling below nisab interrupts cash hawl under adopted policy | flag only; historical calculation pending |

## References to verify before production
- Al-Nawawi, Al-Majmu' Sharh al-Muhadhdhab, Kitab al-Zakah: chapters on gold/silver, jewelry, debt and hawl.
- International Islamic Fiqh Academy, Resolution 21 (9/3), paper currencies: contemporary treatment of currency as money.
These are reference leads, not independently verified citations in this package. Obtain qualified review of the gold benchmark, cross-currency aggregation, jewelry conditions, and newly acquired wealth before release.

Stocks, crypto, receivables and ambiguous assets require review. No automatic exemption. Currency conversion, historical nisab, hawl, ownership and final calculation are not implemented in this package. Sure model mapping must be verified against the actual checkout.

## Phase 1–4 source review (not religious approval)
- International Islamic Fiqh Academy resolution 21 (9/3), https://iifa-aifi.org/en/33231.html — contemporary paper money is subject to monetary zakat; this does not settle every Shafi'i aggregation detail.
- Shafi'i debt answer citing Mughni al-Muhtaj 1:604 and al-Minhaj al-Qawim 2:121: https://islamqa.org/shafii/qibla-shafii/33932/zakat-debts-zakat-and-sadaqa/ — supports the adopted no-debt-deduction position; secondary source, primary text still needs review.
- Egyptian Dar al-Ifta, https://www.dar-alifta.org/ar/fatwa/details/18349 — supports lunar year and 2.5%; uses 21-karat gold and a different debt approach, so NOT authority for our pure-gold benchmark or Shafi'i debt position.
- Al-Nawawi primary text chapters remain review leads. Jewelry, mixed currencies, newly acquired wealth, joint ownership, gold benchmark and precise continuity policy still require qualified review. Do not mark as approved on the basis of this document.

The existing rules class is unchanged; its digest is preserved. Historical balance and ownership intervals are now read by the runner. Unknown new acquisitions remain unresolved rather than falsely completing Hawl.
