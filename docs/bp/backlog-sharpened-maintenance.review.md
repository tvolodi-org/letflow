# Cross-check of the sharpened backlog page of the area maintenance (T-4012)

DOCS ONLY. Nothing was run on QA. Reviewed page: `docs/bp/backlog-sharpened-maintenance.md` (T-3926, 4 items: T-3766, T-3791, T-3817, T-3818). Compared with the other nine `docs/bp/backlog-sharpened-*.md` (assets, designer, exam, master, mes, platform, procurement, stock, tenant-admin). Every code place below was read with `git show origin/main:<path>` / `git grep ... origin/main` in the product checkout (no clone). Rule: D-251/D-252 (core as in the books, tenant customization preferred, two sources, UNVERIFIED marked, no invented clause numbers).

Result in one line: 1 item is already delivered on main and its acceptance is wrong (T-3766), 3 verdicts agree with a correction (T-3791, T-3817, T-3818), 6 code places moved or are wrong, 2 cross-area inconsistencies.

## 1. Sources: do they exist, are they cited the same way?

| Check | Finding |
|---|---|
| Source row page `docs/backlog-candidates-maintenance.md` (T-3743) | Not on main (`git ls-tree` finds no such file). The page says so in line 3. Same statement in designer, exam, master, mes, tenant-admin pages: consistent. |
| ISO 55001:2014, EN 13460:2009, Palmer | Marked UNVERIFIED (line 6-8). Same form as assets (ISO 55001 "clause UNVERIFIED"). OK. **But** line 9 says the three describe the work-order life cycle and then admits none applies to the 4 items: the "two sources per module" are therefore not used by any note. Acceptable (honest), but the rule D-251/D-252 asks for two sources per ITEM where a business rule is involved; none of the 4 is a business rule, so no gap. |
| OWASP ASVS V4 (M-1) | "UNVERIFIED section number": same wording as tenant-admin, stock, designer, master. Consistent. |
| ISO/IEC 25010:2011, Crispin & Gregory 2009, flutter.dev (M-4, M-5) | UNVERIFIED, no clause. Consistent form. But **no other area cites these**: a browser/phone step is a test-tool item, and the other pages (platform, tenant-admin, designer SC items) name only the product rule + runner README for tool items. Not wrong; add nothing. |
| `EN 13460:2009` | Title "Maintenance — Documents for maintenance". Cited without title on the page; give the title or leave as "UNVERIFIED". No clause invented: OK. |
| Source cited by task id | Line 3 cites "T-3817 and T-3818" depend on M-3. M-3 is not on the page: see 4 (T-3817). |

Inconsistency S1: the page writes "ISO 55001 ... the clauses on operation and performance evaluation" (line 6) as if the clause topics were known, while stating clause numbers are not re-opened. The topic names are from memory too. Proposed text: "ISO 55001:2014 (asset management systems), requirements. UNVERIFIED: clauses not opened in this step."

## 2. CORE vs TENANT CUSTOMIZATION split across areas

Rule applied by the other pages: a note states (a) what is core (same for every tenant), (b) the named customization point (setting, template, process definition, pack field) or "none", and a refusal is always core.

- T-3766: "all core, no customization": same as tenant-admin's refusal rows ("the refusal itself is CORE"). OK.
- T-3791: "platform feature, core only, credentials are platform configuration". Same as the platform page (provisioner credential, P-09). OK. Note the platform page records `bearer_env` as DELIVERED for the provisioner (`BP-PLATFORM-06-provisioner.json`, #5394), so the maintenance page's "runner cannot send a per-step bearer" is correct only for these two credentials, see 3.
- T-3817: "screens are core; customization: none; flag decides existence". The flag `:maintenance_enabled` is a RELEASE flag in `config/config.exs` (false), `config/test.exs` (true). Other areas (designer scheduled-jobs screen, T-3786) call a module flag a "precondition" and not a customization point. The maintenance page does both: line 9 lists the flag among "customization points of the module" and line 41 says "tenant customization: none". **Inconsistent inside the page.** Proposed: the flag is a deployment precondition, not a tenant customization; the customization points of the module are the numbering of WR/WO and the tenant's work-order process definition.
- T-3818: names the technician form as a tenant customization (the work-order task is the tenant's process definition). The same fact is not stated for T-3817 although the order screens open the same task. Add one line to T-3817: "the order page opens the tenant's task form; its fields are the tenant's".
- Format difference only: maintenance writes "Core vs tenant" as item 2 of 4; designer uses "(1)..(3)"; stock uses bullets; platform uses 7 numbered parts. Not a content fault.

## 3. Code places: do they still exist on origin/main?

Read at the tip of `origin/main` on 4 Dec 2026. "OK" = the cited line holds the cited thing.

| Cited place | State |
|---|---|
| `lib/letflow/modules/maintenance/router.ex::GET /api/v1/modules/maintenance/orders` `authz_unmatched(:ordinary)` | OK |
| `lib/letflow/api/authorized_router.ex` macro, marker `:UnmatchedRoute`, `Response.not_found` | OK. **But see the T-3766 finding: the 404 is not what a tenant admin sees.** |
| `orders_router_test.exs` helpers `req/4`, `mnt/4` lines 76-90 | OK (`req` 76-88, `mnt` 90) |
| `config/config.exs`, `config/test.exs` | OK |
| `config/runtime.exs` (export hash) | OK.  (owner list hash) OK |
| `lib/letflow/routers/maintenance_v1.ex::GET /maintenance/v1/problem-reports` (two GETs) | OK (`/problem-reports`, `/error-groups`) |
| `lib/letflow/routers/maintenance_owner_list_v1.ex::POST /maintenance/v1/owner-list/import` POST `/import` | OK |
| `lib/letflow/plugs/report_export_auth.ex` | OK (`call/2`, the `with` of the bearer). The plain 404 for a missing hash is at `call/2` too. |
| `web/src/modules/maintenance/maintenanceRoutes.tsx` | OK, but the cited range lists SIX routes plus `my-orders` is not inside 19-27 (the range ends at `orders/:id`). The page says "request form, list, detail, orders list, new order, order detail, my-orders": my-orders is beyond line 27. Proposed: "" after re-reading, or drop "my-orders" from the list. |
| `test/letflow/permission_matrix_test.exs` | **WRONG PATH.** The file is `test/letflow/api/permission_matrix_test.exs`; line 1006 is right in that path (`key not in [:UnmatchedPlatformPath, :UnmatchedRoute]`). |
| `test/letflow/api/platform_scope_inventory_test.exs` | OK |
| `tenant_wide_default_routes.txt` "327 lines" | OK (327 now) |
| `scripts/uat/runner.py` (BEARER_ENV_RE rule) | **MOVED.** The regex is `scripts/uat/runner.py` (`BEARER_ENV_RE`); the check "bearer_env only a UAT_QA_PROVISIONER_* name, on a `platform_route` step, without bearer" is `scripts/uat/runner.py`. Lines 4062-4064 now validate a different field (`responses/api/path/body/accept`). |
| `scripts/uat/runner.py` `_bearer_extra` | OK (the function starts at 1942; the `bearer_env` branch is 1954-1960) |
| `scripts/uat/runner.py` "step-kind dispatcher" (and "start from `scripts/uat/runner.py`", twice) | **MOVED / WRONG.** `scripts/uat/runner.py` is `SWEEP_MAX_PAGES = 50`; 4023 is part of the sweep validator. The step kinds are listed in `DO_KINDS` at `scripts/uat/runner.py` (api, upload, wait_task, wait_mail, assert_no_mail, login, first_signin, assert_only, repeat, parallel, sweep, module_installed, tenant_onboarded, page_through, client1_tool, tenant_retention, for_each); the dispatch of `do` keys is around `scripts/uat/runner.py` (`wait_task`, `upload`). A new kind goes into `DO_KINDS` and the dispatch there plus the validator near 4109. |
| "grep of `browser` and `playwright` in the runner finds none" | Re-run: `git grep -n "browser\|playwright" origin/main -- scripts/uat/runner.py` is empty. Claim holds. |
| `test/uat/processes/SEC-MAINTENANCE-05-no-credential-refused.json`, `rc-maintenance.json`, `rc-sec-maintenance.json` | OK, exist |
| `apps/mobile/lib/features/maintenance/work_orders_screen.dart`, `apps/mobile/test/features/maintenance/work_orders_test.dart` | OK, exist (widget tests M1..M5) |
| `test/letflow/modules/maintenance/unmatched_test.exs` "is new; grep is empty today" | **FALSE NOW.** The file exists on main, added by `49564b6f0` (#5404, "Close BP-MAINTENANCE-21 gap"). See T-3766. |

Moved or wrong summary: runner.py 3902-4023 and 4062-4064 (moved), permission_matrix_test path, my-orders range, `unmatched_test.exs` (delivered).

## 4. Verdicts, item by item

### T-3766 (M-1) page says READY: DISAGREE. Already delivered; close, do not queue.
- `git log origin/main -- test/letflow/modules/maintenance/unmatched_test.exs`: `49564b6f0 feat(maintenance): Close BP-MAINTENANCE-21 gap: ExUnit test for the unmatched-route refusal (#5404)`. The map entry BP-MAINTENANCE-21 exists for it.
- The acceptance of the page is also wrong on the answer: the moduledoc of the delivered test says an unknown path for a TENANT_ADMIN gets the uniform **403** (the authorisation plug denies the `:UnmatchedRoute` marker before the router's 404, so the caller learns nothing about which paths exist). The page expects 404 and a "401 before the match" assertion by running; the 403 is the authorization plug's policy for the marker (same marker excluded in `test/letflow/api/permission_matrix_test.exs`, handled in `test/letflow/api/authorization_tenant_admin_test.exs`, `test/letflow/api/authorization_tenant_auditor_test.exs`).
- Corrected verdict text: "NEEDS A CHANGE OF THE ROW: delivered by #5404 (`unmatched_test.exs`, BP-MAINTENANCE-21). Nothing to build. If a follow-up is wanted, it is a gap check of the delivered test against: unknown path as tenant admin (403, same body as another module), wrong verb, no credential (401), no stack trace. The 404 of `authz_unmatched` is reached only where the policy lets the caller through (platform tenant rule, `test/letflow/api/platform_admin_outside_platform_test.exs`)." This pattern (verdict "delivered, close it") is the one assets, designer, platform and tenant-admin pages already use; the maintenance page missed it because it was written before #5404 merged or did not grep `unmatched`.

### T-3791 (M-2) page says NEEDS A CHANGE (split): AGREE, with corrections.
- Core claim holds: only `UAT_QA_PROVISIONER_*` names are accepted as `bearer_env` (`scripts/uat/runner.py`), and only on a `platform_route` step. The delivered platform P-09 (`BP-PLATFORM-06-provisioner.json`, #5394) confirms the mechanism exists for the provisioner credential only.
- Correct the lines: cite `scripts/uat/runner.py`, not .
- "The export and import credentials are other secrets (the plain bearer of the mount)": add that the export and the owner-list hashes must differ or boot stops (`config/runtime.exs`), so a scenario needs TWO env names, not one.
- "Whether QA has either hash is UNVERIFIED": correct and consistent with the platform page's "not seen deployed" wording. Keep.
- The BP-20 half "no token / wrong token, same 401" is playable now: agree. But the page also lists "hash not configured: plain 404" as part of `lib/letflow/plugs/report_export_auth.ex`: that 404 is `call/2` at line 40 branch `_unset`; the scenario cannot tell 404-by-config from a missing route, so write "401 or 404, both are refusals; name which in the file after the first run" and do not hard-code.
- Cleanup of the imported item: the page says "say how". Add: the owner-list mount has no delete route in `maintenance_owner_list_v1.ex` (only `post "/import"` at :33), so the scenario must be re-run tolerant ("second post of the same item is skipped" is the idempotence the BP-13 step proves); say so in the row.

### T-3817 (M-4) page says NEEDS A CHANGE (add QA flag as dependency): AGREE, with corrections.
- The missing prerequisite is real: `:maintenance_enabled` is false in `config/config.exs`; no QA file in `deploy/`, `.github/`, `config/` sets it (`git grep maintenance_enabled origin/main -- deploy .github config` finds only config.exs and test.exs). Whether QA has it on is UNVERIFIED: say "not seen deployed", not "QA answers 404" as a fact (line 48 states it as fact).
- Corrected text for line 48: "Module flag off: the module's routes answer as absent. On QA the flag is `false` in `config/config.exs` and no deploy file sets it; whether the QA tenant has the module is UNVERIFIED (not seen deployed). Precondition of the whole item."
- "M-3 is not described here": confirmed, M-3 is not on the page and the page cannot be checked against it. Proposed row text: "depends: the QA flag; M-3 not described in the task text, restate it or drop it."
- Place: replace the dispatcher lines (see section 3) with `DO_KINDS` `scripts/uat/runner.py`.
- "BP-09 and BP-10 change from partial to implemented": the map (`docs/bp/maintenance.md`) lists them; the page should say what status they carry today (not re-read by the page). Add the status read from `docs/bp/maintenance.json`.
- Overlap warning missing: T-3817 and T-3818 both edit `runner.py` (the page says `after` is needed: agree) and T-3791 also touches the runner's bearer handling: add T-3791 to the same ordering (three tasks, one file).

### T-3818 (M-5) page says NEEDS A CHANGE (rewrite the row smaller): AGREE.
- The widget test `work_orders_test.dart` (M1..M5) exists; the proof of the list on a fake network is there. The reduction "BP-MAINTENANCE-11 played through the M-4 browser step on the PWA" is sound and is the same pattern as the exam page (E3 waits on E1).
- Correction: "the technician sees only the orders assigned to them; another user sees none" is a property of the generic task inbox (`/api/v1/tasks/inbox`), not of `work_orders_screen.dart`; assert it as the inbox's rule and cite the route's test, not the screen. I did not open the inbox handler in this review (UNVERIFIED which test pins it): the writer must grep it first.
- Add the dependency on T-3817 (the browser step) and on the QA flag explicitly in the row; today it says "needs the same QA flag" only in the verdict.

## 5. Cross-area inconsistencies to fix

1. **Delivery check missing on maintenance only.** Assets, designer, platform and tenant-admin pages open with a "delivered" table or verdict. The maintenance page has none, and the one item that is delivered (T-3766) is marked READY. Fix: add the delivered line for T-3766 (#5404).
2. **Line-number drift in `runner.py`.** The same wrong anchor (`scripts/uat/runner.py`) risks being copied into the two runner tasks (T-3817, T-3818) and into any other area's runner item (master T-3792 and platform T-3774 also name runner places): each writer must re-open `runner.py` at the tip; `DO_KINDS` is the stable anchor.
3. **Flag wording** (see 2): "precondition" in designer and tenant-admin pages, "customization point" on line 9 of the maintenance page. Use "precondition".
4. Verdict vocabulary is the same on all ten pages (READY / READY after X / NEEDS A CHANGE OF THE ROW): consistent.

## 6. Corrected one-line verdicts for the queue

| Task | Page verdict | Review verdict |
|---|---|---|
| T-3766 | READY | **Delivered by #5404: close it.** Expected answer is the uniform 403 for a tenant admin, not 404. |
| T-3791 | NEEDS A CHANGE (split) | Agree. Runner task first (two env-named bearers), then BP-20 "no/wrong token" half now. |
| T-3817 | NEEDS A CHANGE (QA flag) | Agree. Flag is UNVERIFIED on QA; order with T-3791 and T-3818 (one file). |
| T-3818 | NEEDS A CHANGE (smaller row) | Agree. Depends on T-3817; the "only own orders" rule belongs to the inbox. |

## 7. Not done in this review (stated plainly)

- The `tasks/inbox` handler and its test were not opened: "technician sees only own orders" is UNVERIFIED here.
- Whether QA runs with the maintenance flag on, and whether QA has either SHA-256 configured, cannot be read from the repository and was not probed (D-194: nothing on QA).
- Clause numbers of ISO 55001, EN 13460, ISO/IEC 25010, ASVS were not opened by the page and not by this review: they stay UNVERIFIED.
- Status of BP-MAINTENANCE-09/10/11 in `docs/bp/maintenance.json` was not read in full; the map `.md` lists them.
