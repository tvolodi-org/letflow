# HR build slice 5 design: the codes table (kind of time to the tenant's own code, with legend)

DESIGN ONLY (T-4376, 10 Dec 2026). Owner decisions: D-268 item 4 (codes are a translation table), D-276 (the HR build starts;
no questions to the owner; the BA decides by the documents and the sample and marks UNVERIFIED what it cannot read), D-277
(masking, encryption and reveal are postponed: nothing in this slice is masked or encrypted; the table is ordinary
configuration). Audit row: `docs/bp/hr/hr-audit-2026-12.md` section 1.7 and section 2 row 5. Read against the trunk at commit
d9a3ff8bc. Process rows: BP-PLATFORM-51 and BP-PLATFORM-52 in `docs/bp/platform.json`. Nothing is built by this page.

## 1. What the slice delivers, in one paragraph

The system knows a FIXED list of kinds of time (worked day, sick leave, business trip ...). Each tenant keeps a table that
gives every kind its own short code, a legend text and two flags. Every HR document, the timesheet screen and every printed
timesheet work with the KIND and show the CODE through this table. A tenant that never touched the table sees its country's
default codes. A kind with no code is shown as "no code" on the settings screen and is flagged when a timesheet month is
closed (the check itself is built with H6). This slice builds the table, its settings screen and the read functions that H5
(vacation) and H6 (timesheet) call; it builds no timesheet and no HR module.

## 2. Practice and sources (D-251, D-252)

**Practice followed:** a time-recording sheet records per employee per day the kind of time, as a short code or a number of
hours, with a legend of the codes printed on the sheet; the employer fixes the form and its codes by its own act where the law
does not prescribe one.

| # | Source | What it gives this design | Mark |
|---|---|---|---|
| S3 | The owner's sample timesheet workbook (outside every repository, read in place on 10 Dec 2026; nothing copied) | the codes and their meanings, the legend block on every month sheet, the totals per code, hours written as a number | verified from the example |
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015, Art. 79 point 3 (the employer sets the timesheet form), as the sample's instruction sheet and the blog page say | the tenant, not the system, owns the codes | **UNVERIFIED**: the official text was not read (adilet.zan.kz gave no article text, README "Legal claims") |
| S7 | Unified form T-13 "Timesheet" of the Russian Federation, State Statistics Committee resolution No. 1 of 5 Jan 2004: a letter code and a digit code per kind of time, with the list of kinds | the kind list is the family of this form; letter codes per kind | **UNVERIFIED**: cited from the BA's knowledge, the resolution was not opened in this task |
| S8 | smena24.kz/blog/tabel-ucheta-rabochego-vremeni-2026 (README S3, read 7 Dec 2026) | the same codes as the sample | a commercial blog, UNVERIFIED |

The sample is read in place only (D-261): this page names kinds, codes and field names, no person, no number of a person.

### CORE (as in the books)

- Time is recorded by KIND; a code is only how a kind is written. The system stores the kind, never the code.
- A printed sheet carries the legend of the codes it uses.
- One code means one kind inside one tenant (otherwise the printed sheet cannot be read back).
- Worked time is written as a number of hours; the other kinds as a letter code.

### TENANT CUSTOMIZATION (what a tenant may change; all upgrade-safe, the rows live in the tenant)

- the code of each kind (or no code), the legend text, the flag "counts as worked time", the flag "counted in the totals";
- a row can be reset to the country default.
- NOT changeable: the list of kinds (system-fixed, D-268); adding a kind of its own is not offered (a deviation would be a core
  change, flagged to the owner, not done).

## 3. The kinds of time (system-fixed, D-268; list from `first-slice.md` H6 item 2 and `entities.md` 1.9)

| Kind (system key, planned) | Meaning | KZ default code | Legend (default, ru) | Counts as worked | In totals |
|---|---|---|---|---|---|
| `worked_day` | worked day | hours (the cell shows the number of hours) | "Число — отработанные часы" (S3) | yes | yes (days and hours) |
| `shortened_day` | shortened day | hours | — (no code in S3; the cell shows hours) | yes | yes (days and hours) |
| `night_work` | night work | none | none | yes | no |
| `overtime` | overtime | none | none | yes | no |
| `holiday_work` | work on a day off or a public holiday | none | none | yes | no |
| `day_off` | day off | В | "Выходной день" (S3) | no | no |
| `public_holiday` | public holiday | П | "Праздничный день" (S3) | no | no |
| `annual_leave` | annual paid leave | О | "Ежегодный оплачиваемый отпуск" (S3) | no | yes |
| `additional_leave` | additional leave | none | none | no | no |
| `unpaid_leave` | leave without pay | ОЗ | "Отпуск без сохранения заработной платы" (S3) | no | no |
| `study_leave` | study leave | none | none | no | no |
| `maternity_childcare_leave` | maternity or child-care leave | none | none | no | no |
| `sick_leave` | sick leave | Б | "Больничный (временная нетрудоспособность)" (S3) | no | yes |
| `business_trip` | business trip | К | "Командировка" (S3) | no | yes |
| `downtime` | downtime | none | none | no | no |
| `absence` | absence without good reason | Н | "Неявка без уважительной причины" (S3) | no | yes |

Decisions taken here (the BA's, from the sources; the PM is told):

1. **Only the sample's eight codes are prefilled.** The other eight kinds start with NO code (the owner: "night work, overtime
   and work on a holiday get the tenant's own codes, no letter is fixed here", `first-slice.md` H6 item 2). Inventing letters
   for them would put a rule into the product that no source carries. The settings screen lists them as "no code".
2. **"Counts as worked" and "in totals" follow the sample.** The sample counts days and hours from the hour cells only and
   gives totals for О, Б, К, Н; so a business trip is NOT counted as worked time by default. UAT assumption, to be confirmed by
   the process owner: labour practice often treats a trip day as worked time; the tenant flips the flag if so.
3. **The hours kinds.** `worked_day` and `shortened_day` show "hours" by default (the sample writes 8, 11, 4,5). A tenant may
   give them a letter instead (the T-13 family writes a letter, S7 UNVERIFIED); then the print shows the letter and the hours
   go to the totals only.
4. **Country default from a file.** The defaults live in a country-pack file beside the working calendar (planned
   `priv/country_pack/KZ/time_codes.json`), read at compile time as `lib/letflow/country_pack/working_calendar.ex` reads
   `working_calendar_*.json`. The tenant's country is `settings["country"]` (`lib/letflow/country_pack.ex`). Rows the
   tenant never edited are not stored; the table read merges the stored rows over the country default. So existing tenants
   need no backfill, and a change of country changes only the rows the tenant did not edit.
5. **No dates of validity.** A code change applies from the moment it is saved. "Old prints are not changed" (`first-slice.md`
   H6 item 2) is met by H6: a closed month keeps a SNAPSHOT of the table it was closed with (function in section 5, stored by
   H6); reprinting a closed month uses the snapshot.

## 4. Rules of a row (checked by the save, each refusal names its field)

| Rule | Refused with (planned reason) |
|---|---|
| the kind is one of the system list | `time_kind_unknown` |
| the code is empty, the word "hours" (only for a kind that counts as worked), or 1 to 4 letters or digits that are not all digits (a number is read as hours) | `time_code_invalid` |
| no two kinds of the tenant carry the same code (case-insensitive) | `time_code_taken` (names the other kind) |
| the legend is at most 200 characters (UAT assumption, to be confirmed by the process owner: the printed legend line must fit one line of an A4 landscape sheet) | `time_legend_too_long` |
| "in totals" with an empty code is refused (a total column needs a heading) | `time_code_required_for_totals` |

Every saved change writes the normal change-log line (who, when, kind, old and new code), as every tenant configuration
change does; nothing is masked (D-277).

## 5. Who, where, which function (the BP rows)

| Step | Actor and permission | Screen | Route (planned) | Function (planned) |
|---|---|---|---|---|
| see the table | tenant administrator, new permission `TimeCodesManage` (in the administrator's catch-all; configuration, not HR data, so not carved out like `:HrAccess`, `lib/letflow/api/authorization.ex`) | `admin/time-codes` (mounted like `admin/approval-routes`, `web/src/router.tsx::admin/approval-rules -> ApprovalRulesPage`) | `GET /api/v1/time-codes` (forwarded like `/approval-routes`, `lib/letflow/plugs/api_pipeline.ex`) | `Letflow.TimeCodes.table/1` |
| change a row | same | same, inline row edit, Save | `PUT /api/v1/time-codes/:kind` | `Letflow.TimeCodes.put_row/3` |
| reset a row to the default | same | same, "Reset to default" per row | `DELETE /api/v1/time-codes/:kind` (removes the stored row) | `Letflow.TimeCodes.reset_row/2` |
| show a kind as a code | any HR screen or print (H5, H6), reading inside its own route under `:HrAccess` | — | — (server-side call, no route of its own) | `Letflow.TimeCodes.code_for/2`, `legend_for/2` (the legend of the kinds used), `missing/2` (kinds used with no code) |
| freeze for a closed month | H6 month close | — | — | `Letflow.TimeCodes.snapshot/1` (a plain map stored with the closed month) |

Why the controls page's "tenant administrator configures the time-code table" (`docs/bp/hr/controls.md`) is kept: the
table is configuration, it holds no personal data, so the administrator owns it; the Chief HR Officer sees the codes in the
HR screens. The permission pattern is the one of approval routes (`lib/letflow/routers/approval_routes.ex`,
`:ApprovalRoutesManage`). A new atom is chosen over reusing `:ApprovalRoutesManage` or `:ModulesManage` because the table is
neither, and because the HR module does not exist yet (H1 is slice 6), so module settings (`lib/letflow/routers/tenant_modules.ex::PUT /api/v1/tenant/modules/:module_id/settings`)
cannot hold it. The alternative "one key in tenant settings" (`lib/letflow/identity/tenant_settings.ex`) was rejected: a
16-row table with per-row rules and a change log per row does not fit a settings value.

Refusals: a user without `TimeCodesManage` gets the platform's forbidden answer on every route and nothing changes; another
tenant's table is never reachable (the table is a tenant table, schema-per-tenant, INV-1; the routes take no tenant id).

## 6. Browser scenario outline (D-275; file planned `test/uat/browser/BP-PLATFORM-51-time-codes-ui.json`)

Format: `docs/bp/uat-browser-scenario-format.md`. Tenant and actor: `actor-sss-rehearsal-admin` (tenant `sss-rehearsal`,
TENANT_ADMIN, `test/fixtures/uat/actors.yaml`); no HR module and no HR tenant are needed, so nothing is installed.
The live login of that actor is checked by the build task, not here. Labels are written by meaning; the build task takes the
exact texts from the i18n catalogue it adds.

| Step | Actor | What happens | Expected |
|---|---|---|---|
| U1 | admin | open the Time codes entry of the settings menu | the table lists the sixteen kinds; rows without a code are marked "no code" |
| U2 | admin | read the code of "sick leave" at the start | record it (do not assert the default: another run may have changed it) |
| U3 | admin | set the code of "downtime" to a test code `Z9`, Save | the row shows `Z9`; the legend can be typed |
| U4 | admin | set the code of "study leave" to `Z9` too, Save | refused under the field: the code is taken by "downtime"; the row keeps its old code |
| U5 | admin | set the code of "business trip" to `123`, Save | refused under the field: a code may not be only digits |
| U6 | admin | "Reset to default" on "downtime" | the row shows "no code" again (cleanup of U3) |
| U7 | a user without the permission (`actor-sss-rehearsal-storekeeper`) | open the Time codes address directly | no table; the not-allowed page; nothing changed |

Cleanup: U6 restores the only row the walk changed. The one refusal step for unauthorized access is U7.

## 7. Build tasks of the slice (in order; each under about 500 lines and 15 files)

| # | Task | Files (planned) | Needs |
|---|---|---|---|
| B1 | `feat(platform): the kinds of time and the tenant codes table: closed kind list, KZ default codes file, tenant table, context with the row rules, change-log line, snapshot (HR slice 5, D-268)` | `lib/letflow/time_codes.ex`, `lib/letflow/time_codes/kinds.ex`, `lib/letflow/time_codes/row.ex`, `priv/country_pack/KZ/time_codes.json`, one tenant migration, the tenant manifest line, `test/letflow/time_codes_test.exs` (about 8 files, 400 lines) | nothing (P-1 merged, d9a3ff8bc); moves the tenant-table pins (`@expected_tenant_tables`) |
| B2 | `feat(platform): time codes routes GET, PUT, DELETE under a new permission TimeCodesManage (HR slice 5)` | `lib/letflow/routers/time_codes.ex`, the forward in `lib/letflow/plugs/api_pipeline.ex`, `lib/letflow/api/authorization.ex`, `priv/permission_matrix/effective.golden` (regenerated), router test with the forbidden and the cross-tenant case, the position pins a new core atom moves (about 12 files) | B1 |
| B3 | `feat(web): the Time codes settings screen admin/time-codes (HR slice 5)` | page and hook under `web/src/pages/admin/time-codes/`, `web/src/router.tsx` line, nav entry, en/ru/kk catalogue keys, a harness fixture, tests, the screenshot matrix (about 10 files) | B2 |
| B4 | `test(platform): browser scenario BP-PLATFORM-51 time codes (section 6)` and flip BP-PLATFORM-51/52 to `implemented` with their code_refs | `test/uat/browser/BP-PLATFORM-51-time-codes-ui.json`, `docs/bp/platform.json`, `docs/bp/platform.md` | B3 |

What later slices take from this one: H5 (vacation) calls `code_for/2` to show the leave kind on its order and balance; H6
(timesheet) calls `code_for/2`, `legend_for/2`, `missing/2` at close and stores `snapshot/1` with the closed month; the
timesheet print template reaches the codes only through these functions (`entities.md` 1.12).

## 8. Not in this slice

The timesheet itself, the month close and its "no code" flag (H6); Kazakh legend defaults (the sample has Russian only; kk
legend texts are left empty for the tenant, UNVERIFIED wording); a digit code beside the letter (the T-13 family has one, S7
UNVERIFIED; not asked by the owner); masking or encryption of anything (postponed by the owner, D-277).
