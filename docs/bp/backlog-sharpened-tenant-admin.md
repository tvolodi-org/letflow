# Sharpened backlog notes: area tenant-admin (T-3930)

Docs only. Read against `origin/main` on 3 Dec 2026 (branch merged, 0 behind). The input page named in the task
(`docs/backlog-candidates-tenant-admin.md`, T-3748) is NOT in the tree; the item rows came from the task text.
Design rule D-251/D-252: the CORE is the functionality as in the books; the tenant customizes by setting, template
or process definition. Every source below is cited from memory of the standard or book and is marked
**UNVERIFIED** (no clause number is given where I could not check one; none is invented).

**Headline: five of the nine rows are already delivered on main** (verdicts below). The rows were written before
the merges #5382-#5385 and the `forwarded_mounts` fix #5166. Do not build them again.

Common sources for the security rows (B1-B5): ISO/IEC 27001:2022 Annex A, access control and logging themes
(UNVERIFIED clause numbers: not given); OWASP ASVS 4.0 chapters V4 (access control) and V12 (files and resources)
(chapter level only, UNVERIFIED); OWASP API Security Top 10 2023, API1 (broken object-level authorization) and
API5 (broken function-level authorization) (UNVERIFIED). Core vs tenant for all five: the refusal itself is CORE
(not customizable); the roles that hold each permission are the tenant's customization (role grants), so the scenarios
assert the default role matrix of the tenant under test, not a rule.

---

## NOTE FOR T-3779 (TA-B1) Runner static check and the root route of a two-part prefix

1. Practice: a static check must agree with the router (test oracle fidelity; no standard clause, a tooling rule).
2. Core vs tenant: all core (scripts). No customization point.
3. Place: `scripts/uat/check_processes.py:75-83` (`forwarded_mounts`, reads the `forward("/tenant/x", to: ...)` lines of
   `lib/letflow/plugs/api_pipeline.ex:222-271`) and `:207-218` (`Routes.match`, the branch
   `mount + route` for a route of only wildcards or an empty path). Test: `scripts/uat/tests/test_check_processes.py:318-346`.
   I ran `Routes.match` on main: PUT `/api/v1/tenant/scope-enforcement`, PATCH `/api/v1/tenant/settings`,
   POST `/api/v1/tenant/solutions`, POST `/api/v1/tenant/role-scope-grants`, PUT `/api/v1/tenant/logo`,
   GET `/api/v1/tenant/config-bundle`, POST `/api/v1/number-sequences` all return True; an unknown
   `/api/v1/tenant/nothing-here` returns False.
4. Acceptance already met by 3 tests. Remaining gap (optional, tiny): a test that names a root route of a two-part
   prefix with an EMPTY route string (`authz_put "/"`), for example `tenant/scope-enforcement`.
5. **Verdict: NEEDS A CHANGE OF THE ROW.** Already delivered by #5166 (`117ba758f`); the five security rows it
   "unlocks" are now scripted. Close the build task; keep at most a 10-line extra test.

## NOTE FOR T-3810 (TA-B2) Root-route scenarios: role matrix and cross-tenant (BP-33, 34, 44)

1. Sources as above (ASVS V4, API Top 10 API1/API5; UNVERIFIED clauses).
2. Core vs tenant: refusal core; role grants tenant.
3. Place: delivered by `021da6b39` (#5383): `test/uat/processes/SEC-ID-09-root-routes-per-role.json` (15 steps,
   `bp_entry` BP-TENANT-ADMIN-33, dry_run block present), plus `SEC-ID-03`, `-07`, `-08`.
   `docs/bp/tenant-admin.json` BP-33/34/44 still say `partial`: the honest remainder is the cross-tenant (BP-34)
   write on `tenant/solutions` and `tenant/settings`, which `tenant-admin.json` lists but SEC-ID-08 may not cover
   fully: read SEC-ID-08 against the BP-34 task list before writing anything.
4. Acceptance for a remainder only: each root route of the BP-33 list has one step per role (admin 2xx,
   storekeeper 403) and the cross-tenant ids answer the same as unknown ids (INV-5).
5. **Verdict: NEEDS A CHANGE OF THE ROW.** Delivered by #5383. Reduce to a gap check: diff the routes named by
   BP-33/34/44 with the `calls` of the four SEC-ID files and only fill holes.

## NOTE FOR T-3811 (TA-B3) Upload refusals: logo, users xlsx, config bundle (BP-38)

1. Sources: OWASP ASVS V12 (file upload: type, size, content check); OWASP File Upload Cheat Sheet (UNVERIFIED).
2. Core vs tenant: limits and allowed types are core; the logo feature itself is switched by the setting
   `:tenant_logo_upload_enabled` (default false, `config/config.exs:236`), a deployment setting, not a tenant one.
3. Place: delivered by `9464cb5fb` (#5384): `test/uat/processes/SEC-TENANT-ADMIN-01-upload-refusals.json` (9 steps).
   Pitfall that still matters: with the flag off the logo route answers 404 (`tenant_logo.ex:25-31`), so the logo
   refusal steps are meaningless unless the QA tenant has the flag on (state this as a precondition; the map
   BP-38 stays `partial` for this reason, if the flag is off on QA).
4. Acceptance: wrong type 4xx with the allowed list (`tenant_logo.ex:21`), oversize 413, wrong signature refused,
   re-read shows nothing stored.
5. **Verdict: NEEDS A CHANGE OF THE ROW.** Delivered (#5384). Open only the question "is the logo flag on in QA".

## NOTE FOR T-3780 (TA-B4) Missing credential on company routes (BP-37)

1. Sources: OWASP ASVS V2/V3 (authentication, session), RFC 6750 section 3 (bearer token, 401 with
   `WWW-Authenticate`) (UNVERIFIED section numbers).
2. Core vs tenant: core.
3. Place: delivered by `382766102` (#5382): `SEC-ID-09-no-credential-on-company-routes.json` (11 steps, anonymous actor).
4. Acceptance: met by the file; a check of `BP-37` text in `tenant-admin.json` ("wrong, expired, other-realm credential
   and unknown host") shows these three cases are NOT in the file: they need a token minted by another realm and an
   expired one, which the runner cannot produce today (state as a runner gap, not a BA gap).
5. **Verdict: NEEDS A CHANGE OF THE ROW.** Delivered for "no token"; the row's remaining cases are a runner task.

## NOTE FOR T-3812 (TA-B5) Token escalation and self-approval with a minted token (BP-35, 40)

1. Sources: OWASP ASVS V4 (privilege escalation); separation of duties as in ISO/IEC 27001:2022 Annex A
   "segregation of duties" control (UNVERIFIED number); COSO internal control, principle on segregation (UNVERIFIED).
2. Core vs tenant: the guard is core (`lib/letflow/engine/separation_of_duties.ex:82`); which node requires it is
   tenant (approval rules, `PUT /approval-rules/:definition_name/:node_id`, `approval_rules.ex:38`).
3. Place: delivered by `161d00f3f` (#5385): `SEC-ID-09-minted-token-cannot-escalate.json` (10 steps) and BP-40's
   file path in the same commit. `docs/bp/tenant-admin.json` still shows BP-35/40 `partial`.
4. Acceptance: a token cannot mint a token (refused); the same user cannot complete the task of a document it
   created when the rule is on; the document stays pending.
5. **Verdict: NEEDS A CHANGE OF THE ROW.** Delivered (#5385). The "A: one extra seeded actor" option was settled by
   the file's own saved-secret steps; close the task.

## NOTE FOR T-3781 (TA-B6) Web: audit log CSV export button

1. Sources: RFC 4180 (CSV format; the route emits CRLF lines and a header, `audit.ex:149,407`); ISO/IEC 27001:2022
   Annex A logging control, protection of log information (UNVERIFIED number).
2. Core vs tenant: export is core; who may read the audit is a role grant (`AuditRead`).
3. Place: ALREADY ON MAIN: `web/src/pages/admin/AuditLogPage.tsx:105-121` (`onExport`, `auditApi.exportCsv`),
   button `:146-148`, truncation notice `:152-157` (header `x-audit-export-truncated`), messages `audit.export`,
   `audit.export.truncated`, `audit.export.failed`; test `web/src/pages/admin/__tests__/AuditLogPage.t1557.test.tsx:67-80`.
   Delivered by `19fc7d2e8` (#4097).
4. Acceptance: nothing to build.
5. **Verdict: NEEDS A CHANGE OF THE ROW.** The row's premise (no button) is wrong; close the task as already
   delivered. If a gap exists it is a test of the `failed` state: check the test file for `audit.export.failed` first.

## NOTE FOR T-3813 (TA-B7) Web: number sequences screen (BP-29)

1. Sources: document numbering as gapless/unique series in accounting practice: ISO 9001:2015 clause 7.5.3
   (control of documented information, identification) (UNVERIFIED); Directive 2006/112/EC art. 226 requires a
   sequential unique invoice number (UNVERIFIED article); Fowler, *Patterns of Enterprise Application Architecture*
   (identity field) (UNVERIFIED, concept only).
2. Core vs tenant: the numbering engine and the uniqueness are core; key, prefix, padding and period are the tenant's
   setting (`@definition_keys ~w(key entity_type prefix padding period)`, `number_sequences.ex:37`).
3. Place: API only (no web file mentions `number-sequences`; I grepped `web/src`). Routes `number_sequences.ex:39` POST and
   `:49` GET, permission `NumberSequencesManage`, `scope: :tenant_wide`. Web start: a new `web/src/pages/admin/`
   page, a route in `web/src/router.tsx` beside `admin/approval-rules` (`:172`), wrapped in
   `<RequirePermission permission={P.NumberSequencesManage}>`.
   **The API is create + list only: no update, no delete.** The row's "sets the document number format" means
   "creates a definition once"; the screen must say a definition cannot be changed (a wrong prefix needs a new key).
   Refusals: 422 `invalid number sequence definition` (changeset), 422 `entity type cannot be numbered` (managed,
   append-only or unknown type: one text on purpose, `number_sequences.ex:97-103`); 403 without the permission.
4. Acceptance: list shows rows; create form with the five fields; both 422 texts shown by their catalogue keys;
   the screen is hidden from a role without the permission; a nav entry (list route only) with the count pins
   (`navRoleWalk` EXPECTED_COUNT, label pins) and kk catalogue values not equal to ru unless allow-listed.
5. Pitfalls: the nav pins, catalog completeness, `navigation-exceptions.md` only for detail routes (there are none);
   a page using `useQuery` must import `QueryStateBoundary`, or put the query in a hook under `web/src/hooks/`;
   size form fields s/m/l; harness screens in an own fixture file with one registry line at the END; screenshot matrix
   is required. **Verdict: READY** after one correction of the text: say "create and list only".

## NOTE FOR T-3814 (TA-B8) Web: configuration bundle and logo (BP-17, 18)

1. Sources: configuration as code / environment promotion practice (Humble and Farley, *Continuous Delivery*, 2010,
   ch. on managing configuration; UNVERIFIED chapter); ASVS V12 for the logo upload (UNVERIFIED).
2. Core vs tenant: bundle format and import validation are core; the contents are the tenant's configuration.
3. Place: `web/src/pages/admin/AppearanceSettingsPage.tsx` has no logo or bundle code (grepped). Routes:
   `tenant_logo.ex:25` PUT and `:29` DELETE (permission `TenantSettingsManage`), `tenant_config_bundle.ex:28` GET export,
   `:32` POST `/import`. Pitfalls the code shows:
   (a) **the logo route answers 404 unless `:tenant_logo_upload_enabled` is true** (default false,
   `config/config.exs:236`): the screen must show the logo block only when the route exists, or the row needs the
   flag turned on first (a deployment decision: flag it for the owner);
   (b) the PUT body is the RAW image bytes with the image content type (`tenant_logo.ex:36-44`), and `web/src/api/client.ts`
   has `postRaw` (`:408`) but no raw PUT: add a `putRaw` there (shared file, a same-file lock with siblings);
   (c) the bundle import is JSON, the export `parts` option exists (`export_parts`), read it before the UI offers parts;
   (d) the import is a tenant-wide write: confirm dialog and the refusal texts of `tenant_config_bundle.ex`.
4. Acceptance: upload png/jpeg/webp shows the new logo; other type shows the refusal; remove restores the default;
   export downloads a JSON file; import of a bad file shows the server's reason and changes nothing.
5. **Verdict: NEEDS A CHANGE OF THE ROW.** Split it: (i) bundle export/import (no flag), (ii) logo (behind the flag,
   plus `putRaw`). The row's 480 lines in one change is too large for one review and two features share only a page.

## NOTE FOR T-3821 (TA-B9) Web: notification templates and delivery log (BP-26)

1. Sources: the template-and-channel split is the notification pattern of Hohpe and Woolf, *Enterprise Integration
   Patterns* (2003), "Message Translator" (UNVERIFIED); GDPR art. 5(1)(c) data minimisation for what a delivery log keeps
   (UNVERIFIED); placeholder allow-lists are a defence against template injection (OWASP, UNVERIFIED).
2. Core vs tenant: the COMPILED catalogue of keys and placeholders is core (`notification_templates.ex:60`, no write
   route); the TEXT of a key per locale is the tenant's customization (`PUT /:template_key`, `:69`); delete returns the
   core default (`:73`).
3. Place: existing web: `web/src/api/notificationTemplates.ts` (catalogue only) and
   `hooks/useNotificationTemplateCatalogue.ts`. Routes: GET `/` `:40` (tenant overrides), PUT `/:template_key` `:69`,
   DELETE `:73`, POST `/:template_key/preview` `:77` (all `NotificationTemplatesManage`, held by TENANT_ADMIN and
   PLATFORM_ADMIN in `priv/permission_matrix/effective.golden:300,860`); log: GET `notification_deliveries.ex:22` with
   `?status=` (422 `status is invalid`), rows carry `template_key, locale, recipient_user_id, status, reason,
   trigger_ref, inserted_at`. The row's "split in two" is right: slice 1 list, edit, preview, delete (reset to default);
   slice 2 the log.
4. Acceptance slice 1: list the catalogue keys with an "overridden" mark; edit subject and body per locale; preview shows
   the rendered text; an unknown placeholder is refused with the server reason; delete restores the default.
   Slice 2: log table with a status filter; an invalid status is not offered (closed list).
5. Pitfalls: heavy page, so the 5 s vitest timeout on a loaded host (known flake class); `P.NotificationTemplatesManage`
   must exist in the web permission constants; nav pins; `reason` may carry an address, so show it only to the holder of
   the permission (the route already guards it). **Verdict: READY** as two tasks (slice 1 first); the row's two-slice
   split must be queued as two tasks, not one.

---

Summary table

| T-id | Item | Verdict |
|---|---|---|
| T-3779 | TA-B1 | NEEDS A CHANGE: delivered #5166 |
| T-3810 | TA-B2 | NEEDS A CHANGE: delivered #5383, reduce to a gap check |
| T-3811 | TA-B3 | NEEDS A CHANGE: delivered #5384 (logo flag precondition open) |
| T-3780 | TA-B4 | NEEDS A CHANGE: delivered #5382 (other cases are a runner task) |
| T-3812 | TA-B5 | NEEDS A CHANGE: delivered #5385 |
| T-3781 | TA-B6 | NEEDS A CHANGE: button exists (#4097) |
| T-3813 | TA-B7 | READY (text: create and list only) |
| T-3814 | TA-B8 | NEEDS A CHANGE: split bundle / logo; logo behind a flag, needs `putRaw` |
| T-3821 | TA-B9 | READY as two tasks |
