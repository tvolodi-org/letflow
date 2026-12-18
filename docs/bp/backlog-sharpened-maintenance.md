# Sharpened backlog notes: area maintenance (T-3926)

DOCS ONLY. Written 2026-12-03 against `origin/main` of the worktree (merge "Already up to date"); every `file:line` below was read. Rule: D-251/D-252 (core = as in the books, tenant customization preferred, at least two sources per module, unverifiable citation marked UNVERIFIED, no invented clause numbers). The source row page `docs/backlog-candidates-maintenance.md` (T-3743) is not in this tree; the rows are taken from the task text. Item M-3 (the dependency of T-3817 and T-3818) is not described in the task text and is not on this tree: its content is UNVERIFIED here.

Sources used for the maintenance module as a whole (core = CMMS work request, work order, assignment, completion, close):
- ISO 55001:2014 (asset management systems), the clauses on operation and performance evaluation. UNVERIFIED: clause numbers not re-opened, not quoted.
- EN 13460:2009 (maintenance documentation). UNVERIFIED: not re-opened.
- Palmer, R. D., *Maintenance Planning and Scheduling Handbook* (McGraw-Hill, several editions): request, planning, scheduling, execution, close-out. UNVERIFIED edition.
These three describe the work-order life cycle; none of them says anything about tests, runner steps or credentials, so for the four items below the "standard" is the product's own rule set (security invariants, `docs/agents/instructions/security-invariants.md`) and the runner's README. That is stated plainly rather than padded with citations. Customization points of the module itself (not of the tests): the two document types WR and WO and their numbering (`registration_test.exs` M-05), the release flag `:maintenance_enabled` (false in `config/config.exs`, true only in `config/test.exs`), and the tenant's own process definitions for the work-order task.

## NOTE FOR T-3766 (M-1: ExUnit test for the unmatched-route refusal)

1. Practice and sources: INV-5 of the product (not-found and forbidden are indistinguishable) and INV-8 (no crash on a realistic failure path); OWASP ASVS V4 access control, "deny by default" (UNVERIFIED section number). Nothing in ISO 55001 or Palmer applies.
2. Core vs tenant: all core. No customization point: a path outside the module's routes must answer the same plain 404 for every tenant.
3. Place: the refusal is `authz_unmatched(:ordinary)` at `lib/letflow/modules/maintenance/router.ex::GET /api/v1/modules/maintenance/orders` (verified); the macro is `lib/letflow/api/authorized_router.ex` (marker `:UnmatchedRoute`, answers `Letflow.Api.Response.not_found`). Start the test from `test/letflow/modules/maintenance/orders_router_test.exs` (helpers `req/4`, `mnt/4` at lines 76-90 go through the full `Letflow.Router` with a real bearer token; flag is on in `config/test.exs`). The file `unmatched_test.exs` is new; `grep -rn unmatched test/letflow/modules/maintenance` is empty today.
   Acceptance:
   - an authenticated tenant admin calling an unknown path under the maintenance mount (for example a GET of a name that is no route) gets 404 and the same body as an unknown path under another module of the same tenant;
   - a known path with a wrong verb is also refused, with the same body and no allowed-verbs hint (decide by running it: the expected answer is what the macro renders, read it, do not assume 405);
   - no maintenance data and no stack trace in the body;
   - a caller with no credential on the same unknown path gets the 401 of the pipeline, not the 404 (the pipeline runs before the match; assert by running).
   Refusal cases: those are the four lines above. Pitfalls: `async: false` and Sandbox `:auto` like the neighbours (moduledoc of `orders_router_test.exs`); a new test file under `test/letflow/modules/maintenance/` is mapped by `lf.sh test` only as a changed file, so run it by explicit path; no new route is added, so the route-scope table (`test/fixtures/route_scope/tenant_wide_default_routes.txt`, 327 lines) and the G11 inventory (`test/letflow/security_probe/g11_route_inventory_probe_test.exs`) must NOT move: if either goes red, the test added a route by mistake. `test/letflow/api/permission_matrix_test.exs` and `test/letflow/api/platform_scope_inventory_test.exs` already exclude `:UnmatchedRoute`.
4. Verdict: READY. Note for the row: "light" is right; the value text is slightly off: the refusal is untested but not invisible, it is declared in the macro, so say "a regression of the catch-all is not caught".

## NOTE FOR T-3791 (M-2: runner scenario files for BP-MAINTENANCE-12, -13, -20)

1. Practice and sources: the walkthrough rules of the BA skill and `scripts/uat/README.md` (the runner is the authority for step kinds); INV-4 (secrets by reference, never in files or logs). ISO 55001 / Palmer: not applicable (platform export, not a maintenance process).
2. Core vs tenant: platform feature, core only; the credentials are platform configuration (`config/runtime.exs` `LETFLOW_PROBLEM_REPORT_EXPORT_SHA256` `LETFLOW_OWNER_LIST_SHA256`), not tenant data. No customization point.
3. Place: routers `lib/letflow/routers/maintenance_v1.ex::GET /maintenance/v1/problem-reports` (two GETs) and `lib/letflow/routers/maintenance_owner_list_v1.ex::POST /maintenance/v1/owner-list/import` (POST `/import`, body cap 45,000,000 bytes), plug `lib/letflow/plugs/report_export_auth.ex` (hash not configured: plain 404; missing, malformed, wrong: same 401). Existing neighbours: `test/uat/processes/SEC-MAINTENANCE-05-no-credential-refused.json` (refusal on the tenant routes only, not these mounts) and the registry `test/uat/chains/rc-maintenance.json` / `rc-sec-maintenance.json`.
   THE ROW IS WRONG ON ITS DEPENDS FIELD ("none, API only"): the runner can send a per-step bearer only from an environment variable matching `BEARER_ENV_RE`, which is a `UAT_QA_PROVISIONER_*` name on a `platform_route` step (`scripts/uat/runner.py`, `1942-1954`). The export and import credentials are other secrets (the plain bearer of the mount), so a scenario cannot send them today. Also the 404 "hash not configured" case depends on QA configuration which no scenario can read; whether QA has either hash is UNVERIFIED (not seen deployed).
   Acceptance if the row is changed to be playable:
   - BP-12: the export with its credential answers 200 with groups carrying a count of companies and no company id or e-mail;
   - BP-13: the import with its own credential stores a new item and a second post of the same item is skipped (count read at run time, never fixed);
   - BP-20: no token, malformed token, wrong token answer the same 401 on all three routes; the export token is 401 on the import; an OIDC token is 401;
   - cleanup: say how the imported item is removed, or mark the scenario as re-run tolerant; an import into the platform company is persistent (hygiene rule (a) of the BA skill).
   Pitfalls: `test/uat/chains/*.json` is the shared registry (another area's red is not yours; entries must resolve to a process file, and a SEC process must be listed in `rc-sec-*`); ids are taken after `git fetch` by grep of origin/main and open branches; refusal steps name the route's own atom and the grant, here "no atom: credential-only mount".
4. Verdict: NEEDS A CHANGE OF THE ROW: split it. First a runner task (a per-step bearer from a named environment variable for these two credentials, with the redaction of the runner), then the three files. BP-20 can be written for the "no token / wrong token" half now, since that needs no secret; the "right credential" half cannot.

## NOTE FOR T-3817 (M-4: runner browser step for module screens, BP-09 and BP-10)

1. Practice and sources: ISO/IEC 25010:2011 (usability / functional suitability) as the general ground for checking a screen; Crispin & Gregory, *Agile Testing* (2009), the testing quadrants. UNVERIFIED: neither re-opened, no clause cited. The binding rule is the product's own: a scenario names a label only if it is in the i18n catalog (`present`/`says` rule).
2. Core vs tenant: the screens are core (`web/src/modules/maintenance/maintenanceRoutes.tsx`: request form, list, detail, orders list, new order, order detail, my-orders). Tenant customization: none on the screens; the flag `:maintenance_enabled` decides whether the module exists at all.
3. Place: `scripts/uat/runner.py` has the step-kind dispatcher at lines 3902-4023 (`api`, `upload`, `wait_task`, `login`, `first_signin`, ...); there is NO browser kind (grep of `browser` and `playwright` in the runner finds none). A new kind goes there and in the validator at about ; tests in `scripts/uat/tests/`.
   Acceptance (3-5 lines):
   - a step kind opens a given SPA route as a named actor and records that the screen rendered, by a data-testid or a catalog label that exists in `web/src`;
   - an actor without the guard permission sees the refusal screen, not the data;
   - the browser is a runner-side dependency named in the README; the runner without it reports NOT RUN, never a PASS;
   - BP-09 and BP-10 change from `partial` to `implemented` only when their files run green and the code and a test exist (honest status rule).
   Refusal cases: wrong role, no login, module flag off (QA is off today: `config/config.exs`, so QA answers 404 for the module, and no screen can be walked there until the flag is on for the QA tenant: this is a precondition, UNVERIFIED whether the owner will turn it on).
   Pitfalls: `scripts/uat/` changes are a smoke (the pilot smoke plays them, T-3312 and following); same-file locks with T-3818 (both edit `runner.py`: `after` must be set); a step kind the runner lacks must not be written as a partial script.
4. Verdict: NEEDS A CHANGE OF THE ROW: heavy is right, but "depends: M-3" cannot be checked (M-3 is not described here), and the real prerequisite is the QA flag, which the row does not name. Add: "QA tenant with the maintenance flag on" as a second dependency; otherwise the step is built and nothing can be played.

## NOTE FOR T-3818 (M-5: runner phone/PWA step for BP-MAINTENANCE-11)

1. Practice and sources: as M-4 (ISO/IEC 25010:2011, UNVERIFIED; Crispin & Gregory 2009, UNVERIFIED), and the Flutter testing documentation (flutter.dev, "Testing Flutter apps"; UNVERIFIED page not opened).
2. Core vs tenant: core. The screen is `apps/mobile/lib/features/maintenance/work_orders_screen.dart` reading the generic task inbox (`/api/v1/tasks/inbox`) and opening the generic task screen; the work-order task itself is the tenant's process definition, so the technician's form is a tenant customization point.
3. Place: the only test today is `apps/mobile/test/features/maintenance/work_orders_test.dart` (a widget test with a fake network layer, as `stack-flutter` demands). The runner has no phone step (see M-4). Start from the dispatcher `scripts/uat/runner.py`.
   Acceptance:
   - the widget test already proves the list for a faked inbox; the new step must prove the same on the PWA build served by QA, not on a fake;
   - the technician sees only the orders assigned to them; another user sees none of them;
   - the step reports NOT RUN when no device or browser engine is configured.
   Refusal cases: an unassigned user; a user of another tenant (isolation, INV-1).
   Pitfalls: `runner.py` is shared with T-3817: the two tasks need `after` between them; a Dart change needs `flutter analyze` and `dart format` on the changed files only (never over the whole project).
4. Verdict: NEEDS A CHANGE OF THE ROW: "heavy" hides a split. The Flutter widget test exists and is the right proof of the screen; what is missing is a PWA run on QA, which is the M-4 browser step pointed at the PWA route and needs the same QA flag. Rewrite the row as "BP-MAINTENANCE-11 played through the M-4 browser step on the PWA" (smaller), and keep the native phone out of the runner.
