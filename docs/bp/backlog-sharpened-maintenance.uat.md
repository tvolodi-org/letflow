# Maintenance sharpened backlog: acceptance outlines (T-4022)

Docs only (D-194): nothing was run on QA, no scenario file edited, no product change. These are plans, not results.
Source revision: `origin/main` read through `git show origin/main:<path>` (no clone).
Input: `docs/bp/backlog-sharpened-maintenance.md`, the final verdict of each NOTE FOR section.
Standing rule D-251/D-252: the maintenance life cycle (request, work order, assignment, completion, close) is core as in the
books; the sources the input page names (ISO 55001:2014, EN 13460:2009, Palmer's Planning and Scheduling Handbook) are UNVERIFIED
there (not re-opened, no clause cited) and are not re-cited here: no scenario below tests a maintenance practice.
Tenant customization point: the work-order task of the tenant's own process definition; none is exercised here.

READY set: **T-3766 (M-1) only.** T-3791 (M-2), T-3817 (M-4) and T-3818 (M-5) carry the verdict "NEEDS A CHANGE OF THE ROW";
for them this page gives only the runner gap and the part of the acceptance that can be written today, marked NOT READY.

<!-- Scope: qoimeks-qa2 (the one roster tenant that can carry the maintenance module); the same outline runs as an ExUnit test on the local fixtures.
Actors: actor-qoimeks-qa2-admin (login qoimeks-qa2-admin, TENANT_ADMIN) and anonymous; live login is UNVERIFIED, a precondition of a future run.
Host and screens: no screen is used; the routes are checked in source (lib/letflow/modules/maintenance/router.ex::GET /api/v1/modules/maintenance/orders and lib/letflow/api/authorized_router.ex). No host contacted under D-194.
Data: none; no seed count is asserted. A real order id is read at run time only if a "known path, wrong verb" step needs one.
Executable: the API steps are expressible in the runner; the ExUnit form (the real acceptance of the row) is a test file, not a scenario. The blocker below applies to the runner form.
Dry run: not run; D-194 forbids it. -->

## How the runner scenarios are written (read, not copied)

Read for style: `test/uat/processes/SEC-MAINTENANCE-05-no-credential-refused.json` (anonymous refusal steps, `expect_refused` with
`status`, a `dry_run.blocked_by` marker) and `test/uat/processes/SEC-MAINTENANCE-01-start-route-refused.json`.
Step shape: `actor`, `do` (`api`, `path`, `body`, `headers`), `expect` or `expect_refused`, optional `save`.
Matcher rule (`scripts/uat/README.md`, the `expect` paragraph): `{"present": true}` proves a key exists even when null or empty;
it never proves a number or a non-empty list, so every step below that uses it has a **says** that states why.

Actors (`test/fixtures/uat/actors.yaml`): `admin` = actor-qoimeks-qa2-admin (TENANT_ADMIN of the tenant); `anonymous` = the
runner's no-credential sentinel, not a login. A second tenant's administrator is needed for one case: only listed if the roster has
one for a tenant that has the module; today none has it (see the blocker), so that case stays in ExUnit.

## BLOCKER for every runner form of this page (not a gap of this page)

The module sits behind the release flag `:maintenance_enabled`: false in `config/config.exs`, true only in `config/test.exs`.
`SEC-MAINTENANCE-05` carries `dry_run.blocked_by: module-not-installed-on-active-tenant` for exactly this reason: on QA every module
route answers 404 whether the path exists or not. For the unknown-path refusal this makes the runner form **useless as proof**:
a 404 from "module off" and a 404 from the catch-all are the same answer. Therefore the acceptance of T-3766 is the ExUnit file
(flag on in `config/test.exs`); the runner outline below is written to be played only when the flag is on for the tenant
(precondition: owner decision, UNVERIFIED whether it will be taken), with `blocked_by` kept until then.

## T-3766 (M-1) READY: refusal of an unmatched route under the maintenance mount

Process: platform security check of the catch-all `authz_unmatched(:ordinary)` (`lib/letflow/modules/maintenance/router.ex::GET /api/v1/modules/maintenance/orders`,
macro `lib/letflow/api/authorized_router.ex`, marker `:UnmatchedRoute`, answer `Letflow.Api.Response.not_found`).
Not a business process with a human in it: it is a function-level refusal, so the proof is a test, and the scenario is a thin
witness of the same behaviour (rule of thumb: no human, no process). Status of any resulting file: `planned` until the flag is on.

Scenario outline `SEC-MAINTENANCE-<next free id, taken after `git fetch` by grep of origin/main and open branches>`. No id reserved here.
Must also be listed in `test/uat/chains/rc-sec-maintenance.json` (a SEC process is in none of the chains otherwise: check_catalog fails).

| Step | Actor | Action (business words) | Expected | Says |
|---|---|---|---|---|
| s1 | admin | Ask for a name under the maintenance area that is no route of it | refused 404 (`expect_refused` status 404); the answer carries no maintenance data and no stack text | The system answers an unknown address the way it answers any other address that does not exist, and reveals nothing about the module. |
| s2 | admin | Ask for an unknown name under a different module of the same tenant (a module the tenant has) | same status 404; save the answer's title/code | The reference answer: what "does not exist" looks like for this tenant. |
| s3 | admin | Compare s1 with s2 | the two answers have the same status and the same body apart from the trace id (the runner drops `trace_id` first, as `tenant-admin-27` does) | An outsider cannot tell the maintenance area from any other area by its refusals (INV-5). |
| s4 | admin | Send a known maintenance path with a verb it does not take | refused; **status is what the macro renders, to be read at the first play, not assumed 405**; same body as s1, no allowed-verbs hint | A wrong verb is refused like an unknown address and teaches nothing. |
| s5 | anonymous | Ask for the same unknown name as s1 with no credential | refused **401**, not 404 (the pipeline authenticates before the match) | Without a sign-in the first answer is "sign in", for known and unknown names alike, so the catch-all leaks nothing to a stranger. |
| s6 | anonymous | Ask for the same unknown name with a bearer that is malformed | refused 401, answer identical to s5 | A wrong credential and a missing one look the same. |

Checks after each step: none writes anything, so no cleanup; s1-s6 read-only. "Nothing changed" is shown by the next step answering as before.
Refusal cases requested by the task: no permission (not applicable: the catch-all does not look at a permission, the caller's role does
not change the answer; the storekeeper may be added as an actor with the same 404 and is the "least role" form: expected 404, same body);
other tenant (ExUnit only, see gaps); four-eyes (not applicable: no document and no task is touched).
Empty case: a tenant that has no maintenance data gets the same 404 as one that has (the catch-all runs before any read).
Maximum case: a very long unknown segment (fixed in the test, below the router's own path limit, which is UNVERIFIED here) is refused 404 without a crash (INV-8); in the runner this is one more step s7 with a long literal path.

ExUnit acceptance that decides the row (file `test/letflow/modules/maintenance/unmatched_test.exs`, new; helpers `req/4`, `mnt/4`
at `test/letflow/modules/maintenance/orders_router_test.exs`; `async: false`, Sandbox `:auto`):
- U1 = s1-s3 (unknown path, same body as another module, no data in the body);
- U2 = s4 (wrong verb; the expected status is read from the macro output on the first run);
- U3 = s5-s6 (no credential gives 401, not 404);
- U4 other tenant: a second tenant's admin on the same unknown path gets the same 404, body identical;
- U5 = s7 (long path, no crash).
Pins that must NOT move: `test/fixtures/route_scope/tenant_wide_default_routes.txt`, `g11_route_inventory_probe_test.exs`; if either goes
red, the test added a route by mistake. Run the new file by explicit path (`lf.sh test` maps a new test file only when it is changed).

## T-3791 (M-2) NOT READY: BP-MAINTENANCE-12, -13, -20 (export, import, token refusals)

Verdict of the input: the row is wrong on "depends: none, API only" and must be split (runner task first). What can be said now:
- Acceptance for later: BP-12 export answers 200 with groups that carry a count of companies and no company id and no e-mail; BP-13 import
  stores a new item and a second post of the same item is skipped (counts read at run time); BP-20 no token, malformed token, wrong token
  answer the same 401 on all three routes, the export token is 401 on the import, an OIDC token is 401.
- Refusal cases: the BP-20 list above; no permission atom exists (credential-only mount), so the step names "no atom: credential-only mount".
  Four-eyes: not applicable. Other tenant: the import goes to the platform company only (state it in the scenario).
- Empty case: an export with no reports answers 200 with an empty group list (`present` on the list key, says: the list may be empty).
  Maximum case: an import body above 45,000,000 bytes is refused (cap in `lib/letflow/routers/maintenance_owner_list_v1.ex::POST /maintenance/v1/owner-list/import`); a body of that size cannot
  be a literal in a JSON file: a **runner gap** (generated body).
- Cleanup: an imported item is persistent in the platform company; no undo route is read on this page: mark the scenario re-run tolerant.
- What is writable today: only the BP-20 half "no token / wrong token" (needs no secret).

## T-3817 (M-4) NOT READY: browser step for BP-09 and BP-10

Acceptance outline for the step kind, as a scenario would use it: admin opens the orders list screen (route list in
`web/src/modules/maintenance/maintenanceRoutes.tsx`); the step checks a `data-testid` or a catalog label that exists in `web/src`
(look up before writing; none is named here); a user without the guard permission sees the refusal screen, not the data; the module flag off
gives the not-found screen. Every `present` or text check carries a `says`.
Empty case: the orders list of a tenant with no orders renders its empty state; maximum case: a list longer than one page shows the paging control (labels to be looked up).
Runner gaps: (1) no browser step kind (dispatcher `scripts/uat/runner.py` has none); (2) NOT RUN, never PASS, when the browser is not configured;
(3) screenshot or DOM evidence storage. Prerequisite not named by the row: QA tenant with the maintenance flag on. M-3 is not described anywhere in the input and is UNVERIFIED.
Ordering: `after` must link T-3817 and T-3818 (same file `runner.py`).

## T-3818 (M-5) NOT READY: BP-MAINTENANCE-11 on the PWA

Acceptance outline: technician (a roster user assigned a work-order task, none named here: the roster must be read when the row is rewritten) signs in on the
PWA served by QA, opens the work-orders screen, sees the orders assigned to them; a second user sees none of those; a user of another tenant sees none (INV-1).
Empty case: a technician with no assignment sees the empty state; maximum case: many assignments page or scroll without loss (count read from the inbox answer at run time).
Four-eyes: not applicable to viewing. Runner gaps: the same browser step as M-4 pointed at the PWA route, a mobile-sized viewport, NOT RUN without a browser;
the native Flutter phone stays out of the runner (the widget test `apps/mobile/test/features/maintenance/work_orders_test.dart` is its proof).
Prerequisite: the maintenance flag on in the QA tenant; the technician's form is the tenant's own process definition (customization point).

## Runner gaps in one list

1. Per-step bearer for the export and import credentials of M-2 (`BEARER_ENV_RE` allows only `UAT_QA_PROVISIONER_*` on a `platform_route` step, `scripts/uat/runner.py`, `1942-1954`).
2. Browser step kind (M-4, M-5), with NOT RUN when absent, and a PWA viewport.
3. Generated oversize body for the 45,000,000-byte import cap (M-2) and a long-path literal is allowed only by hand (M-1 s7).
4. Comparison of two answers (M-1 s3: body of s1 equals body of s2 minus `trace_id`): the runner can save values and assert them one by one; a "whole body equal" step is UNVERIFIED as present, so s3 is written as saved fields compared by value.
5. A second tenant's administrator on a tenant that has the module: none in the roster today (M-1 U4 stays in ExUnit).
6. Release flag of the module on QA: not a runner gap, an environment decision (owner).

## Checks done for this page

Every `file:line` cited here was read at `origin/main` through `git show`/`git grep` while writing, including `router.ex`,
`lib/letflow/api/authorized_router.ex`, `SEC-MAINTENANCE-05`'s `blocked_by` and the README matcher paragraph. Lines of the input page that this page repeats
without re-reading (`runtime.exs` hashes, `report_export_auth.ex`, `maintenanceRoutes.tsx`, `runner.py` dispatcher) are quoted as the input gives them; the ones
the input marks UNVERIFIED stay UNVERIFIED here.
