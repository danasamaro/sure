# Assessment from Sure accounts

The preview has separate entry points for the 14 sample scenarios and for
assessing actual Sure accounts. Enable Settings → Preferences → Preview
Features, then go to /zakat/demo and select Assess my Sure accounts.

Confirm the classification and your share for each applicable account. A
blank percentage means unknown. Zero explicitly means no beneficial share.
Confirmations start today and preserve previous dated records. Older
assessments require independently supported historical records. The form
does not backdate them.

The assessment uses stored Sure end-of-day balances for authorized accounts,
ownership and categorization for the relevant dates, exact dated Sure FX
and approved dated Nisab. The history reader looks back up to 370 days.
A date gap, unknown crossing, unresolved acquisition, uncertain transfer,
or incomplete official Hijri coverage can leave the result undetermined.
The existing transfer reviewer still inspects Sure transaction pairs.
Source provenance is displayed where stored. The feature does not assume
the name of the FX provider for older Sure rows or ask for bank credentials.

## Calendar

The default config/zakat/palestine_month_starts.csv has four sourced Palestine
month starts, covering the boundaries for a Dhul Hijjah 1446 → 1447 example.
A Gregorian start of 2025-06-01 has an anniversary of 2026-05-22 using these
records. The reference establishes the calendar only. The separate evidence
for historical wealth, FX, and Nisab remains required.

An administrator may set ZAKAT_OFFICIAL_CALENDAR_CSV to a server-local file.
For new dates, use the same headers and add only audited month-start
announcements, with an HTTPS darifta.ps /news/ URL on each row. Review the
announcement itself before adding a date. The task validates structure, host,
and unique month keys and makes no web requests.

```sh
bin/rails zakat:validate_calendar
```

## Reviewed Nisab policy

The official Palestinian Fatwa Council decision 1-235 gives JOD 7,000 for
1447 AH / 2026. The start and exclusive end of its use in this system must
be agreed by the team; the task does not infer either date. Enter the
references actually reviewed for the active rule artifact. The operator
command saves a versioned, dated source in the existing Zakat tables.
It must only be run after approval. No policy is approved by installing
this patch.

PowerShell example after replacing the review placeholders:

```powershell
$from = "REPLACE_WITH_APPROVED_START_YYYY_MM_DD"
$until = "REPLACE_WITH_APPROVED_EXCLUSIVE_END_YYYY_MM_DD"
$references = "REPLACE_WITH_REVIEWED_RULE_REFERENCE"
docker compose -f .devcontainer/docker-compose.yml exec -T -w /workspace -e ZAKAT_POLICY_REVIEWED=yes -e "ZAKAT_NISAB_FROM=$from" -e "ZAKAT_NISAB_UNTIL=$until" -e "ZAKAT_RULE_REFERENCES=$references" -e ZAKAT_NISAB_JOD=7000 -e ZAKAT_NISAB_REVISION=ps-1-235 -e "ZAKAT_NISAB_SOURCE=https://www.darifta.ps/majles/show.php?id=481#page=1" app bin/rails zakat:record_published_nisab
```

If the team approves a policy for combining assets across currencies, set
ZAKAT_APPROVED_AGGREGATION_VERSION to that reviewed version in the app
environment. The aggregate is otherwise unresolved for foreign currency
holdings. Use an exact-date Sure exchange rate in the requested direction,
including JOD → ILS for the selected Nisab policy. Holiday fallbacks and
automatic market-data or announcement fetches require a separate policy
and are not part of this patch.

## Evidence and limits

- The pilot does not reconstruct missing historical balances from transactions
  or infer ownership of an account from sharing permissions.
- A stored balance increase with uncertain origin remains conservative.
  Independent acquisitions require policy review instead of silently
  inheriting an existing Hawl.
- Approved policies and historical balance/ownership records must cover the
  case being evaluated. The bundled calendar sample covers one month pair.
- Cases and expected outcomes live in demo-casebook.md. Additional integrated
  Rails tests cover saved assessment and a Transfer changed to pending.
