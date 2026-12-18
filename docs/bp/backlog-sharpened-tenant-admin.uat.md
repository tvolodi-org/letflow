# UAT outlines for the READY items of the area tenant-admin (T-4027)

Docs only. Input: `docs/bp/backlog-sharpened-tenant-admin.md` (T-3930), read on `origin/main` on 4 Dec 2026.
No scenario file is written or edited here; these are outlines for the later `uat_design` writers, in the style of
`test/uat/processes/BP-TENANT-ADMIN-27-currencies-read-and-refused-change.json` (actor, `says`, `do`, `expect`,
`expect_refused`, `save`, `cleanup`) and the runner README (`scripts/uat/README.md`, section "One step").
Rule D-251/D-252: the core is the behaviour as in the books; the tenant customizes by setting or template. Sources of the
standard kind are cited at the level the page of T-3930 gives them and stay **UNVERIFIED**; no clause number is invented.

## 1. Which items are READY

Of the nine rows of the input page, only two carry the verdict READY. The other seven are "NEEDS A CHANGE OF THE ROW"
(already delivered or to be split) and get NO outline here: T-3779, T-3810, T-3811, T-3780, T-3812, T-3781, T-3814.

| Item | Row | Outline below |
|---|---|---|
| T-3813 (TA-B7) | web: number sequences screen (BP-29) | A |
| T-3821 (TA-B9) slice 1 | web: notification templates, edit/preview/delete | B |
| T-3821 (TA-B9) slice 2 | web: delivery log | C |

Common facts, re-read in the code on main (not copied from the page):
- Actors of the tenant `qoimeks-qa2` as in the process files: `qoimeks-qa2-admin` (TENANT_ADMIN) and
  `qoimeks-qa2-storekeeper` (STOREKEEPER); `anonymous` for the no-credential step. A second tenant for the cross-tenant case:
  take the one named in `test/uat/processes/BP-MASTER-12-other-tenant-uniform-404.json` (`dry_run`), do not invent one.
- Permissions: `NumberSequencesManage` and `NotificationTemplatesManage` are held by TENANT_ADMIN and PLATFORM_ADMIN
  (`priv/permission_matrix/effective.golden` for the first on PLATFORM_ADMIN; other roles are `false`, for example
  lines 77, 189, 413, 525). STOREKEEPER is not in the golden's `true` rows for them: the writer greps the STOREKEEPER row
  before writing the 403 step (I did not open that line).
- Core vs tenant for both: the refusal and the engine are core; who holds the permission is the tenant's role grant, so
  the 403 steps assert the default matrix of the tenant under test, not a production rule.
- Every step that uses `{"present": true}` carries a `says` that says so (README rule); every outline step below
  names its `says` in one phrase.

## A. T-3813 Number sequences screen (BP-29)

Behaviour (REQ ids: the writer takes them from `docs/bp/tenant-admin.json` BP-29; I did not open them here).
Core: unique numbering (ISO 9001:2015 clause 7.5.3, identification of documented information; Directive 2006/112/EC
art. 226 on a sequential unique number: both UNVERIFIED). Tenant: key, entity type, prefix, padding, period.
API: POST and GET `/api/v1/number-sequences` (`lib/letflow/routers/number_sequences.ex::POST /api/v1/number-sequences`), body keys
`key entity_type prefix padding period` (). There is NO update and NO delete route: a created definition stays.

Screen not yet on main (grep of `web/src` for `number-sequences` finds nothing, T-3930). So the browser steps below are
**WAITING FOR the build task**; the API steps can be written now.

Preconditions: record, at the start, the number of definitions the list returns (do not assert a count); the entity type
used is read from the tenant's own types at run time (a type the tenant can number, not a managed or append-only one).
Create uses a unique key per run (`uat-seq-<run id>`), because there is no delete: say in the header that a run leaves one
definition behind (residue) and add a `residue_allow` entry with the reason (README "Do and do not").

| # | Actor | Step (business language) | Checked after the step |
|---|---|---|---|
| A1 | admin | Opens the Number sequences screen from the navigation | list shown, `says`: the list is `present`; empty tenant shows the empty text, not an error |
| A2 | admin | Reads the list by the API | 200, `$.items` `present` (may be empty); count saved as `n0` |
| A3 | admin | Creates a definition: unique key, a numberable type, prefix, padding, period | 201; answer carries the five fields and an `id` (saved); `$.id` `present` |
| A4 | admin | Reads the list again | 200; the new key is in the list; count is `n0` + 1 (compare only what this walk did) |
| A5 | admin | Creates the same key again | refused as the engine refuses a duplicate: the writer reads `create_definition_audited` for the status and quotes it; if the code answers 422 with the changeset text `invalid number sequence definition` the step says so; if it is not refused, that is a defect against the uniqueness rule, not "current behaviour" |
| A6 | admin | Creates a definition for a managed, append-only or unknown type | 422 `entity type cannot be numbered` (one text on purpose, `number_sequences.ex`); the three type cases answer identically (INV-5 style) |
| A7 | admin | Creates a definition with an invalid padding or empty prefix per the changeset | 422 `invalid number sequence definition`; the writer reads the changeset for the real invalid values |
| A8 | admin | Screen: opens the create form, enters a wrong type | the screen shows the same text from its catalogue key; the writer greps the i18n catalogue first (rule: no invented label) |
| A9 | storekeeper | REFUSAL: reads the list | 403, standard body `insufficient permissions`; nothing returned |
| A10 | storekeeper | REFUSAL: creates a definition | 403, checked before the body is read; admin's re-read of the list still has `n0`+1 |
| A11 | anonymous | REFUSAL: reads the list | 401 (`expect_refused`) |
| A12 | admin of the other tenant | Reads the list | answers only its own definitions; the key created in A3 is NOT in it (cross-tenant, INV-1) |
| A13 | storekeeper | Screen: the navigation | the entry is hidden for a role without the permission; route opened by address shows the no-permission state |
| A14 | admin | Maximum case: key at the length limit and padding at its maximum | accepted at the limit, refused one past it; the writer reads the changeset for the limits and quotes them (the page gives none) |
| A15 | admin | Empty case: tenant with no definition | screen shows the empty state with the create action (needs a tenant without definitions: a runner gap if none exists, see section 4) |

Four-eyes: not applicable (numbering has no approval rule; say so in the header, do not invent one).
Cleanup: none possible (no delete route); residue allowed and named. A "wrong prefix" is corrected by a NEW key; a step
may assert that the screen says "create and list only" (the correction demanded by T-3930), text taken from the catalogue.

## B. T-3821 slice 1: notification templates, edit, preview, delete

Behaviour. Core: the compiled catalogue of keys and their placeholder allow-lists (`GET /catalogue`, permission
`DefinitionsRead`, `lib/letflow/routers/notification_templates.ex`); the tenant's text per key and locale is the
customization (PUT, DELETE, POST preview; permission `NotificationTemplatesManage`). Delete gives back the core default.
Sources of the pattern: Hohpe and Woolf, *Enterprise Integration Patterns* (2003), "Message Translator"; OWASP template
injection defence by a placeholder allow-list (both UNVERIFIED).

Preconditions: the key and its allowed placeholders are read at run time from the catalogue (`$.items[0].template_key`
and its `placeholders`): never a literal key. A locale the tenant supports, read from the tenant's own setting at the
start. Record the list of overrides at the start (the GET `/` answer) and compare to it at the end.

| # | Actor | Step | Checked after the step |
|---|---|---|---|
| B1 | admin | Reads the catalogue | 200; `$.items` `present`; first key and its placeholders saved |
| B2 | admin | Reads the overrides (GET `/`) | 200; `$.templates` `present` (may be empty); whether the key is overridden saved |
| B3 | admin | Preview of a draft subject and body using only allowed placeholders, with `values` | 200; answer has `subject`, `body`, `source`; the placeholders are replaced by the values given; nothing is stored (B2 repeated shows no change) |
| B4 | admin | Preview with a placeholder NOT in the allow-list | refused with the route's reason; the writer reads `NotificationTemplates.preview` and `reply_error` for the status and text and quotes them; the screen shows the server's reason |
| B5 | admin | Saves the override (PUT key, locale, subject, body) | 201 on first save, 200 on a second (the route returns created or ok by outcome); answer carries the saved fields |
| B6 | admin | Reads the overrides | the saved subject and body are there; the screen marks the key "overridden" (label from the catalogue, looked up) |
| B7 | admin | Saves again with a changed subject | 200; B6 shows the new text only |
| B8 | admin | REFUSAL: saves an unknown template key | refused (404 or 422: read `reply_error`); the answer is the same for an unknown key as for a key of no override (INV-5) |
| B9 | admin | REFUSAL: saves with an unknown placeholder, or an unsupported locale, or an empty body | each its own step, each refused; the stored override is the one of B7 |
| B10 | admin | Deletes the override for the locale | 204; B2 shows the key without the override; preview of the key without a draft shows `source` as the core default (value read from the answer, not asserted as text) |
| B11 | storekeeper | REFUSAL: reads the overrides, saves, deletes, previews | four steps, each 403 `insufficient permissions`; B2 repeated by admin is unchanged |
| B12 | anonymous | REFUSAL: reads the overrides | 401 |
| B13 | admin of the other tenant | Reads the overrides | the override of this walk is not in the answer (INV-1); a delete of this walk's key answers the same as a key with no override |
| B14 | admin | Maximum case: subject and body at the length limit | accepted at the limit, refused one past it; limits read from `NotificationTemplates.put` and quoted (the page gives none) |
| B15 | admin | Empty case: tenant with no override | screen lists the catalogue keys, none marked, no error |

Four-eyes: none (no approval rule on templates); stated in the header. Cleanup: B10 deletes the override created; the
cleanup step repeats the delete with `requires`, and the end-state check compares the override list to the one recorded at
the start. Heavy page: the web test of this screen is exposed to the 5 s vitest timeout on a loaded host (known flake,
T-3930), not a scenario matter.

## C. T-3821 slice 2: delivery log

Behaviour. Route GET `/api/v1/notification-deliveries` (`lib/letflow/routers/notification_deliveries.ex::GET /api/v1/notification-deliveries`),
permission `NotificationTemplatesManage`, optional `?status=`, an invalid status answers 422 `status is invalid`
(), rows carry `template_key locale recipient_user_id status reason trigger_ref inserted_at` ().
Source for what the log keeps: GDPR art. 5(1)(c) data minimisation (UNVERIFIED); `reason` may carry an address, so the
reader is the permission holder only.

| # | Actor | Step | Checked after the step |
|---|---|---|---|
| C1 | admin | Reads the log | 200; `$.deliveries` `present` (may be empty); the statuses present are saved |
| C2 | admin | Reads the log with one real status taken from C1 | 200; every row has that status (a loop assertion is a runner gap, section 4: the step checks the first row's `status` only) |
| C3 | admin | Reads the log with an invalid status | 422 `status is invalid`; the screen never offers it (closed list), so the screen step selects only listed values |
| C4 | admin | Screen: opens the log, uses the status filter | table shows the rows; filter changes the rows; empty result shows the empty state |
| C5 | storekeeper | REFUSAL: reads the log | 403, standard body; the `reason` of any row is not returned |
| C6 | anonymous | REFUSAL: reads the log | 401 |
| C7 | admin of the other tenant | Reads the log | no row with this tenant's `trigger_ref`; same answer shape (INV-1) |
| C8 | admin | Maximum case: tenant with more rows than one page | the writer reads the route for a limit or a cursor; the page says nothing, so first read `Notifications.list_deliveries`; if there is no limit, record that as a defect candidate, not an expectation |
| C9 | admin | Empty case | a tenant with no delivery: 200 and an empty list, screen empty state |

Do-not-write: a row of the log is produced by a real notification; the scenario NEVER creates one by a probing write. To get
a row, play a step that triggers a mail through an existing process (for example a task assigned, template `task_assigned`
in the compiled catalogue) and read the log with `wait`/poll (`within_s`, README); if no producing process fits a QA tenant
without a mail relay, C2 and C4 are BLOCKED-by-environment, not PASS.

## D. Header lines to carry in the files (rule R8, six points)

1. Scope: the tenant `qoimeks-qa2` (exists in the roster, `dry_run.tenant` of the sibling files); cross-tenant steps name the second tenant of BP-MASTER-12.
2. Actors: admin, storekeeper (roster); the second tenant's admin must have a login: if not, the cross-tenant step is a stated precondition, not written.
3. Host and screens: API routes above exist on main; the three screens do NOT exist yet (A, B, C browser steps WAITING FOR T-3813 and T-3821 builds); the writer re-greps `web/src/router.tsx` at write time.
4. Data: the numberable type, a template key, a locale (read at run time); a log row needs a producing process (C).
5. Executable: API steps by the runner today; browser steps by the runner's own browser script once the screens merge.
6. Dry run: `uat.sh preflight` with the title "UAT tenant-admin"; not run here (docs only, D-194).

## 4. Runner gaps (what the runner cannot express today)

- No assertion over EVERY row of a list (C2, B2 "none marked"): only a path at one index; the outline uses the first row.
- No "save the start value, restore it in cleanup" (the same gap the BP-27 file names): needed only if a writer wants to
  restore an override; B10 uses a plain delete instead.
- No way to create a tenant with no number sequence or no delivery row (A15, C9): the empty case needs a disposable tenant
  or a re-run-tolerant assertion ("the list answers 200 and may be empty").
- No browser step kind documented in the README for a screen click (the Executable rule says the runner writes its own
  browser script): the browser steps are outlines for that script, not JSON steps.
- Wrong, expired and other-realm credential cases (T-3780 row, not READY here) need a minted token the runner cannot produce;
  listed only because the A/B/C 401 steps cover the "no credential" case alone.
- No delete route exists for number sequences: a residue of one definition per run is unavoidable.

## 5. Open points for the owner (not decided here)

- A5: whether a duplicate key must be refused is read from the code at write time; if the code allows it, that is a defect.
- C8: a log with no limit would be a gap against a normal operational practice; UNVERIFIED, needs the code read first.
- Standard sources are cited from memory of the standard, no clause numbers (D-252); a second recognised source per row
  is given in the T-3930 page and is not re-verified here.
