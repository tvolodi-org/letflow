# Test audit B3: the UAT runner scenarios and the browser (Playwright) suites

Owner D-259 (5 Dec 2026): "an audit of tests: some can be grouped, some rearranged to optimize, to diminish their number and complexity."
Task T-4101. **Analysis only: no test was removed, merged, rewritten or run; no heavy slot was used.** Changes come after the owner has read this page, as normal tasks, measured by the suite minutes before and after on the same data.

Revision read: product `origin/main` (read with `git show` / `git grep` / `git archive origin/main <paths>` piped into a reader; no clone). Counts below were computed by reading the JSON/TS files of that revision (method given per number).

## 1. What exists (counted)

| Layer | Count | How counted |
|---|---|---|
| UAT process scenarios `test/uat/processes/*.json` | **225** files, **2 877** steps in total | every file parsed with `json.load`, `len(steps)`; none unparsable, none has `blocked_by`, all have a `dry_run` block |
| UAT chains `test/uat/chains/*.json` | **19** chain files (`rc-bp-*`, `rc-sec-*`, `rc-sss`, `rc-stock-documents`, `rc-platform`, `rc-maintenance`) | `ls-tree`; `test/uat/chains/rc-sss.json` lists `BP-01..BP-09` in one chain |
| Chain entries | 159 distinct entries, each listed in exactly one chain (no entry counted twice) | entries pooled over all chains; a duplicate-membership count of 0 |
| Playwright specs `web/tests/e2e/**/*.e2e.spec.ts` | **109** files, **493** `test(` blocks, 26 522 lines | regex `^\s*test\(` per file (UNVERIFIED for tests declared in loops/`test.describe` helpers) |
| `waitForTimeout` calls in those specs | **115** | regex count (fixed sleeps; a flake and a time cost) |
| Specs mentioning `test.skip`/`fixme` | 12 files | regex |

Scenario names by prefix (file names): BP-DESIGNER 27, BP-PLATFORM 26, BP-MASTER 16, SEC-STOCK 14, SEC-ID 12, BP-ASSETS 11, BP-EXAM 9, BP-MAINTENANCE 9, SEC-DESIGNER 9, SEC-OLD 9, SEC-PLATFORM 9, BP-PROCUREMENT 8, BP-TENANT 8, SEC-MAINTENANCE 8, SEC-ASSETS 6, SEC-EXAM 5, SEC-MASTER 5, BP-STOCK 4, SEC-PROCUREMENT 4, others <=3, 17 unprefixed (`BP-01..BP-10` style).
Dry-run tenants declared (`dry_run.tenant`): qoimeks-qa2 164 files, bpm-default 30, sss-rehearsal2 16, bilimbaga 14, sss-rehearsal 1. So 73 % of the scenarios share ONE QA tenant, which is why two runs collide (see the collision note in the BA skill, BP-01 s4) and why the runner keeps a tenant lock (`state/uat-runs/locks`).

Largest scenarios (steps): BP-QOIMEKS-CLIENT1-SHAPE-LOAD 85, SEC-PLATFORM-01-permission-matrix-per-role 82, BP-QOIMEKS-REHEARSAL-03 77, BP-PLATFORM-01-register-tenant 59, BP-DESIGNER-34-sub-process-proof 48, BP-PLATFORM-24-definition-drives-execution 46, SEC-DESIGNER-04 38, BP-EXAM-13 34.

## 2. Where the UAT and browser suites run (this decides what is worth optimizing)

1. **Browser specs: only 4 of 109 files are wired into a CI workflow.**
   - `.github/workflows/stock-e2e.yml`: `gate-b-stock`, `gate-b-stock-print`, `gate-b-assets-print` (job timeout 40 min, line 27; started only when `scripts/ci_stock_e2e_paths.sh` matches the changed files, `scripts/ci_stock_e2e_paths.sh`, and always on nightly). `gate-b-relogin` runs only nightly/dispatch (`.github/workflows/stock-e2e.yml`).
   - `.github/workflows/designer-e2e.yml`: `pilot-register-tenant-page` (timeout 10 min, line 20).
   - `ci.yml` has no Playwright step (`git grep playwright` in ci.yml finds only a comment at line 1216 saying the web unit run EXCLUDES `tests/e2e/**`).
   - The other ~105 spec files are reachable only by hand through `npm run test:e2e` (a script of the web package file) or the named scripts (lines 19-21). **Whether anyone runs them is UNVERIFIED**; the 2026-08-24 inventory `docs/testing/REQ-122-e2e-inventory.md` classified 36 of 37 specs of that day BLOCKED-ON-INFRA (Keycloak), and the file is not updated since. So most of the 493 browser tests cost no CI minute and give no signal either: they are the biggest *complexity* item, not a *time* item.
2. **UAT runner scenarios: the smoke plays only a few; the full set runs on QA in chains.** In `state/uat-runs/smoke-*` (603 run files) only 8 distinct processes appear (BP-01, BP-PLATFORM-01/02/04/24/25, BP-DESIGNER-13/34), because the smoke plays the pilot list plus the scenarios the merge changed (project rules, T-3312). The other chains run in the dry-run step of `bp_map` tasks and in release runs; the timing evidence for those is the 22 non-smoke run dirs (2026-11-26..28) below.

## 3. Time measured (from logged data)

Method: sum of `ms` per `process` in each `run.jsonl` (`state/uat-runs/<run>/run.jsonl`, field `ms`), median across runs; step phases `preflight`, `tokens`, `step`, `cleanup`, `residue`.

**Smoke runs (603 run files), median seconds per run of one process:**

| Process | median s | of which steps | cleanup | residue | runs |
|---|---|---|---|---|---|
| BP-DESIGNER-34-sub-process-proof | 194.8 | 18.1 | **167.3** | 7.9 | 77 phase rows |
| BP-PLATFORM-01-register-tenant | 142.6 | 133.5 | 1.9 | 4.9 | 100 |
| BP-PLATFORM-24-definition-drives-execution | 118.3 | 42.9 | **66.7** | 7.1 | 105 |
| BP-PLATFORM-25-designer | 112.6 | 8.5 | **95.6** | 6.2 | 132 |
| BP-PLATFORM-04-script-policy-process | 49.8 | 37.8 | 1.5 | 8.2 | 39 |
| BP-01 | 12.6 | 4.7 | 2.8 | 2.7 | 147 |

Observations (from those numbers): in three scenarios the **cleanup phase is 55-86 % of the time** (DESIGNER-34: 167 of 195 s; PLATFORM-25: 96 of 113 s; PLATFORM-24: 67 of 118 s) while the steps take 8-43 s. Every run also pays `preflight`+`tokens` (about 2.3 s) and `residue` (3-8 s). Summed over all 603 files the phases are: preflight 4 674 s, tokens 476 s, steps 21 449 s, **cleanup 33 990 s**, residue 3 236 s: cleanup is the largest bucket (about 54 % of all logged runner time). *What the cleanup spends its time on is UNVERIFIED here (a wait for a purge/background step or serial deletes); it needs one read of `scripts/uat/runner.py` cleanup and one `run.jsonl` of DESIGNER-34 to name.*

**Chain runs (22 non-smoke run dirs, 45 processes seen):** `rc-sec` ≈ 131.8 s median (10 runs), `rc-sss` ≈ 130.3 s (12 runs). Slowest single processes there: SEC-STOCK-03 20.1 s, BP-09 17.9 s, SEC-STOCK-06 16.7 s, BP-08 14.0 s, BP-02 12.5 s, SEC-STOCK-11 12.8 s, SEC-OLD-05 12.4 s. Only these 45 of 225 processes have a measurement: **the runtime of the other ~180 scenarios is UNVERIFIED** (not in the logged runs). No total for the full set is claimed.

**Browser:** no CI timing was pulled (`gh run view` not run in this step; the Stock e2e job bound is 40 min, `.github/workflows/stock-e2e.yml`, and the Designer job 10 min, `.github/workflows/designer-e2e.yml`; actual durations UNVERIFIED). Per-spec durations are not logged anywhere I could read. `state/lab-tests-durations.json` is the durations of the team's own Python engine tests (3 534 tests, keys like `tests.test_bp_check...`), not of the product, so it is no data for this audit.

## 4. Setup cost per scenario (what every scenario repeats)

Each scenario run repeats: `/health` + tenant probe + token for each actor (`run.jsonl` phases preflight/tokens, ~2.3 s) and the residue check (3-8 s), i.e. a fixed ~6-10 s overhead per process regardless of its step count (median of the rows above: BP-01 has 7 steps and 12.6 s in total, 5.7 s of it fixed + cleanup). For the 225 scenarios the fixed part is on the order of 225 × 6-10 s = 22-37 min **if all were run singly** (computed from the two medians above; a chain shares one preflight where the runner does so, which is UNVERIFIED). This is why the chain form exists, and why small SEC-* scenarios (read-and-refuse, few steps) are the grouping candidates in section 5.

Tenant creation is not a per-scenario cost for 217 of 225 files: they run on a standing QA tenant (section 1). It is a cost only for BP-PLATFORM-01 (register-tenant, steps 133.5 s of its 142.6 s) and the scenarios that provision a throwaway tenant.

## 5. Clusters (candidates), each with the evidence and what the layer alone guards

Risk scale: L = a repeat of an assertion the other layer also makes, M = overlap with different inputs, H = the layers guard different things.

**C1. Stock permission/refusal scenarios SEC-STOCK-01..14 (14 files, one chain `rc-sec-stock`, ~20 s for SEC-STOCK-03 alone) vs the Mix tests.**
- Mix side: `test/letflow/api/permission_matrix_test.exs` (81 tests, `describe` at lines 121, 135, 188: the committed golden permission matrix per role), `test/letflow/modules/stock/quick_count_self_approval_test.exs`, `issue_writeoff_test.exs` (14 tests), `quick_count_test.exs` (40 tests).
- UAT side: `SEC-STOCK-05-permission-matrix.json` ("Permission matrix of the stock area per role: storekeeper, administrator, second administrator", read-and-refuse over the real routes, 29 steps) and `SEC-PLATFORM-01-permission-matrix-per-role.json` (82 steps).
- Overlap: the unit golden proves the role→permission table; the UAT proves the table is actually enforced by the deployed routes with real tokens. **The two are not the same assertion** (grants vs enforcement through the live edge and identity). Only the *repetition inside the UAT set* is a candidate: SEC-STOCK-05 and SEC-PLATFORM-01 both walk "role X calls route Y, expect 200/403" with 111 steps between them; they could share one table-driven scenario body per role. Estimated gain: a 25-40 % cut of those two files' steps (the estimate is mine, from the step counts); risk **M**. The unit golden is the only guard of the permission table when the QA is down; the UAT is the only guard of enforcement on a deployed build.

**C2. Stock document lifecycle BP-01..BP-05 (receive, issue, transfer, count, reversal) vs `test/letflow/modules/stock/*_test.exs`.**
- UAT: `BP-01-receive-goods.json` s1-s3 (create receipt 201 draft, issue, admin completes Post task) and its cleanup reversal; BP-02..05 follow the same shape; ~12.5-17.9 s each in the chain (`rc-sss` ≈ 130 s).
- Mix: `receipt_posting_test.exs` (5 tests), `receipt_fields_test.exs`, `issue_writeoff_test.exs`, `two_side_issue_test.exs`, `quick_count_test.exs` (40).
- Overlap: M. The Mix tests assert posting state and balances at the context level; the UAT asserts the SAME state through the HTTP route plus the My-Tasks claim/complete step across two actors. The UAT is the only guard of the task-routing hop (the admin role label) and of balance-before/after through the real API; the Mix tests are the only guard of the edge cases (fields, tracking, damage). **No removal recommended**; the candidate is the cleanup/reversal tail repeated in every BP-0x (each runs reverse + Reverse task: 2.8 s in BP-01), which could be one shared "restore" fragment if the runner had an include (it has `repeat`/`parallel`/`sweep` kinds, `scripts/uat/runner.py`, not an include; this is a runner feature task, not a deletion).

**C3. Idempotency/crafted-request scenarios (SEC-OLD-05, 28 steps, 12.4 s; SEC-OLD-01..09) vs Mix idempotency tests.** Mix tests use `idempotency_key` in `test/letflow/modules/stock/count_differences_test.exs`, `count_freeze_test.exs`, `test/letflow/modules/stock/count_paperwork_router_test.exs` as a fixture parameter; a grep of `test/letflow/modules/stock` for a test of the *client id retry rule* of the old app found none (the grep `client_id|client-id|idempoten` hits only those fixture lines). So the retry-by-client-id rule is **guarded only by the UAT** SEC-OLD-05: no overlap, **do not touch** (risk H). It is also a place where a missing Mix test is the finding, not a surplus.

**C4. Exam: BP-EXAM-09..13 and SEC-EXAM-01..05 (14 files; BP-EXAM-13 has 34 steps: author category/question/options/exam/rule, assign by candidate and admin, available sessions, ...) vs `test/letflow/modules/exam/*` (46 test files in `test/letflow/**exam**`; e.g. `assignment_routes_test.exs` 17 tests) vs 9 browser specs mentioning exam (`exam-lifecycle`, `exam-taking`, `exam-result`, `exam-result-by-id`, `question-bank`, `question-editor`, `verify-certificate`, `employee-portal`, `a11y-gate`).**
- Three layers assert the assigned-exam path: route tests (`assignment_routes_test.exs`), the UAT (`BP-EXAM-13 s8-s12`: assign 4xx/2xx and listing), and the Playwright exam specs. Overlap **M**; the UAT repeats the authoring chain (s1-s7: category→question→options→exam→rule) that several other BP-EXAM files also perform from scratch (BP-EXAM scenarios do not share fixtures, each creates its own, then cleans up). Candidate: a seeded exam fixture reused by BP-EXAM-09..14 (generator/seed task, name to be decided), cutting each scenario's authoring prefix; estimate unmeasured (UNVERIFIED), BP-EXAM-13 would lose about 7 of 34 steps. The Playwright exam specs are not in any CI job (section 2), so they overlap in intent only; whether they still pass is UNVERIFIED.

**C5. Browser specs vs web unit tests (vitest) of the same screens.**
- Task inbox: `web/tests/e2e/f4-task-inbox.e2e.spec.ts` (29 tests, the largest spec) vs `web/src/pages/tasks/__tests__/TaskInboxPage.{assets,docState,gateb,handover,sodMessage,subject}.test.tsx` (6 unit files) and the GATE B click-through (`gate-b-stock`).
- Canvas: `f2-canvas.e2e.spec.ts` (16 tests, 29 `waitForTimeout`) and `f2-canvas-shoulds`, `f2-definition-list` (13 tests, 10 `waitForTimeout`) vs `web/src/components/canvas/ProcessCanvas.test.tsx`, `PropertyPanel.test.tsx`, `web/src/utils/canvas/__tests__/{editHistory,graphDiff,graphEdit}.test.ts`.
- Overlap **M-L** for pure state logic (edit history, diff, graph edit are already unit-tested without a browser); the browser spec is the only guard of real drag/hit-testing, focus and layout. Candidate for grouping: the six `list-detail-*` slice specs (`list-detail-layout`, `-save`, `-slice2..7`: 8 files) and the layout specs (`doc-list-layout`, `document-panel-layout`, `journal-layout`, `splitter-viewport`) into one layout spec each; and for the **seven `iss-NNNN-*` regression specs** (`iss-0063, 0662, 0664, 0726, 0729, 0737, 0739`: 7 files, one bug each) into one "regressions" spec with a describe per issue. Sharing one login/session per spec instead of per file is the only per-spec setup saving in a serial `workers: 1` run (`playwright.config.ts`: `workers: process.env.CI ? 1 : undefined`, `retries: 1` in CI, `fullyParallel: false`): each file pays Keycloak login again (`helpers.ts`, `global-setup.ts`; the cost is UNVERIFIED, no timing logged).
- Also: `pilot-register-tenant-{designer,page,qa,start-qa}.e2e.spec.ts` (4 files) vs UAT `BP-PLATFORM-01-register-tenant.json` (59 steps, 142.6 s) and `BP-PLATFORM-25-designer.json` (cleanup 95.6 s): the same register-tenant process is exercised at three levels (page-open e2e in CI, the API walk in smoke, the designer scenario). Of these, the designer-e2e job alone (one spec, 10 min bound) runs in CI. Overlap **M**: the page spec guards that the real designer page opens the definition, the API walk guards execution.

**C6. UAT scenarios that are pure duplicates of each other (same route/same state, different tenant).** BP-PLATFORM-24 (46 steps), BP-DESIGNER-34 (48 steps) and BP-PLATFORM-25 all create a definition, run it, then clean it up; their summed cleanup is 330 s in the smoke medians (167.3 + 66.7 + 95.6) and they are all smoke-played. The three prove different things (sub-process, definition-drives-execution, designer opens) by the file titles, but the **cleanup phase is the cost item** (C-time in section 3). Candidate: find why cleanup is long (single largest measured saving in this audit: up to ~330 s per smoke that plays all three, i.e. 5.5 min of the 900 s smoke budget described in the project rules) before any grouping. Risk L for a cleanup speed-up, no scenario content changes.

**C7. `qoimeks-qa2`-bound scenarios (164 of 225).** Not a duplicate cluster but a contention one: all share one tenant, so two runs cannot overlap (tenant lock) and a defect of the tenant state (the `definition_not_active` class of T-2982) turns many scenarios red at once. Moving the read-only SEC-* scenarios to a second standing tenant would allow parallel runs; the effect on suite minutes is unmeasured (UNVERIFIED), and it touches environment provisioning, not tests.

## 6. Rank of candidates by (saving × safety)

| # | Candidate | Estimated saving | Risk | Measured? |
|---|---|---|---|---|
| 1 | Find and shorten the runner **cleanup** phase of DESIGNER-34, PLATFORM-24, PLATFORM-25 | up to ~330 s per smoke playing the three (cleanup medians) | L | yes, medians of 603 run files; cause not yet read |
| 2 | Wire or retire the ~105 browser specs not in any workflow: decide per spec (run nightly, or delete if obsolete) | 0 CI minutes saved today; reduces 493-test maintenance surface | M | counts yes; pass/fail status UNVERIFIED |
| 3 | Group the 7 `iss-*` regression specs and 8 `list-detail-*` specs: fewer files, fewer logins | per-file login time, unmeasured | L | no timing |
| 4 | Table-drive SEC-STOCK-05 and SEC-PLATFORM-01 (111 steps) | 25-40 % of their steps (my estimate) | M | step counts only |
| 5 | Exam authoring prefix as a shared fixture for BP-EXAM-09..14 | about 7 steps per scenario | M | partly (BP-EXAM-13 only) |
| 6 | Reduce `waitForTimeout` (115 fixed sleeps) in specs that do run in CI (only the 4 gate-b/pilot specs matter) | unmeasured; check these 4 first | L | count only; grep of the 4 CI specs not done |

## 7. What this page does NOT show

- No spec or scenario was executed in this step; no pass/fail status of any of the ~105 browser specs outside CI.
- No per-spec Playwright duration and no CI job duration (`gh run view` was not used); the Stock/Designer e2e bounds are the workflow timeouts, not measured runs.
- Runtime of ~180 of the 225 UAT scenarios (only 45 processes occur in the logged runs; smoke covers 8).
- No coverage or mutation tool was run. None is wired for the UAT/Playwright layers in the repo (no coverage step in `stock-e2e.yml`, `designer-e2e.yml`, or `web/package.json`); whether the Elixir side has `mix test --cover` configured was not checked here (UNVERIFIED). So "what a layer is the only guard of" is argued from reading the file names, steps and greps quoted above, not from measured coverage.
- Overlap with Mix/vitest tests was sampled for six clusters, not enumerated for all 225 scenarios; clusters not named here may exist. The Mix side of the audit is another task of this audit series.
- The cause of the long cleanup phase.
- Tenant-creation cost for the throwaway-tenant scenarios beyond BP-PLATFORM-01.
- Any recommendation to delete a test: none is made; every candidate waits for the owner's reading.
