# Classification expansion patch

Apply on top of Stage 3 calculation fix. No migration or seed required.
All nine Sure account types have descriptive categories. Existing supported rules remain unchanged; additional categories are saved as user-confirmed descriptions but remain unresolved in the engine. No new fiqh rule or approval is implied. Investment gold and personal jewelry are available for Other Asset accounts. Purpose choices depend on category; jewelry confirmation only applies to personal jewelry.

Bulk classification uses the existing asset PATCH endpoint with `account_id=bulk`. Explicit selected IDs, confirmation, compatible category/purpose and ownership are required. It replaces selected rows only, in one transaction, with the existing scoped lookup and profile lock. Select accounts of the same compatible type; incompatible selections reject the entire batch. Existing previews remain read-only. Unsupported saved descriptions are not counted in confirmed estimates or final assessments. Historical assessments are unchanged.

Verification: standalone compatibility test 5 runs, 23 assertions; Ruby syntax and JavaScript syntax checks passed. Rails integration test added, not executed in this environment. Test in sure_zakat_test, never production. Browser verification and broader regression tests pending. Existing missing exact-date balances, verified nisab, calendar data and fiqh approval remain blockers for final assessments.
