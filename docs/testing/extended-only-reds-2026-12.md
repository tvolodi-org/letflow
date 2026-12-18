# Extended-only reds, 2-6 Dec 2026: what the impact map misses, and a "contract tests always run" list

Status: input for a decision (T-4150). Nothing here is built. No code or test changed.

## 1. Method and limits

- Source: the CI runs of `main` that FAILED (`gh run list --workflow CI --branch main --limit 200`, which reaches 2 Dec 00:00):
  five, all `schedule` or `workflow_dispatch` (the extended run): 46987822940 (2 Dec 22:43,
  sha a5e97ce13), 47248031253 (4 Dec 01:59, sha
  52c9a180b), 47502219630 (5 Dec 09:03, e9533fd54), 47533031794 (5 Dec 14:53, 37fed558c),
  47589778800 (6 Dec 00:49, 3adecd6bc). Every push run (standard, selective) in the window was
  green. Failing tests are read from the job logs of those runs (`N) test ...` headings).
- Cause commit: found by the content of the failure and `git log` on the touched paths. The
  4 Dec run covers a 24 h nightly window, so its cause is PROBABLE (cb8b9215c), not proven.
  The other four are certain (the fix commits name them: bb644ef6b, b7e54a1e3, 6ef4950db).
- "Would the map select it today": for each cause commit I checked out its tree and ran
  `git diff --name-only <sha>^ <sha> | python3 scripts/ci_select_tests.py --event push --root .
  --plan-out P --deferred-out D` with the CURRENT selector (the one carrying the T-4118 / T-4046
  impact map). "Yes" = the test file is in the plan P; "no" = it is in the deferred list D
  (so it runs only in the nightly). Limit: this says what the selector does TODAY on the old
  diff; it does not say what the selector did at the time of the merge.
- Minutes: from `test/shard_manifest.txt` (estimated ms of run 43187797623, old; files added
  later are not in it and the selector charges them 15 s each). Treat as order of magnitude.

## 2. The reds

| Run | Cause commit | Failing test file (test) | Guard kind | Map selects it today? |
|---|---|---|---|---|
| 2 Dec 22:43 | 157cf5ccc runner scenarios for the designer processes (#5346; its push run 46956047501 was green; repaired by bb644ef6b) | `test/scripts/uat_tooling_test.exs` (the corpus guard of `scripts/uat/tests/test_runner.py`: BP-DESIGNER-13-script-policy.json step s1 uses `present` at kill_switch_on and does not say so) | shipped-scenario corpus check (a text check over the data files `test/uat/processes/*.json`) | no: 231 of 1871 test files related to 13 changed files; "fixture test/uat/processes/BP-DESIGNER-02-lifecycle.json is read by no test we can find"; plan 197 lines, deferred 34, `uat_tooling` in neither |
| 4 Dec | cb8b9215c PILOT-SUB-3 (stock pack gets the parent definition `stock_receive_inspect`) | `modules/stock/posting_registration_test.exs` (B-REG-2: pack ships ten definitions) | shipped-process check (count of shipped definitions) | yes (reserved/selected) |
| 4 Dec | same | `production_tenant_onboarding_runbook_test.exs` (R9: runbook rules = shipped four-eyes steps) | runbook table | yes |
| 4 Dec | same | `modules/fresh_tenant_shipped_active_test.exs` (FT-1: every shipped process ACTIVE) | shipped-process check | yes |
| 4 Dec | same | `modules/stock/stock_approve_tasks_test.exs` (T5/T6b, T1) | shipped-process check (every posting node names the approve step) | yes |
| 4 Dec | same | `modules/stock/upgrade_http_test.exs` (I4 two concurrent applies) | other (pack-upgrade, concurrency; may also be a flake, not proven) | no (deferred) |
| 4 Dec | same | `modules/stock/stock_workbook_import_test.exs` (T-WI-1 roles, scoped reader, query keys) | exact key set | no (deferred) |
| 4 Dec | same | `release/tenant_onboarding_check_test.exs` (SYS-READY: stock draft ready for activation) | shipped-process check | no (deferred) |
| 4 Dec | same | `modules/asset_stock_isolation_test.exs` (I1: table lists exactly the id routes of both routers) | completeness table (routes) | no (deferred) |
| 5 Dec 09:03 | bac453c7e new router `ProcessMetrics` mounted in `ApiPipeline` | `routers/tenant_auditor_routes_test.exs` (AC2: the routers mounted in ApiPipeline are exactly the 50 named in the table; 53 on main today) | completeness table (routers) | no: closure over 300 files, selection capped, deferred |
| 5 Dec 14:53 | 5fe5b1351 PILOT-SUB-6 (assets pack, second composite) | `modules/assets/assets_approve_tasks_test.exs` (AA-1, AA-3) | shipped-process check | yes |
| 5 Dec 14:53 | same | `modules/fresh_tenant_shipped_active_test.exs` (FT-1) | shipped-process check | yes |
| 6 Dec 00:49 | 2589fb863 stock `can_post` / `four_eyes_on` on the document read | `modules/stock/posting_test.exs` (B-CHK-3: the read carries exactly the documented keys) | exact key set | no (deferred) |
| 6 Dec 00:49 | same | `modules/stock/opening_router_test.exs` (O-READ-1: exact key sets of document and line) | exact key set | no (deferred) |
| 6 Dec 00:49 | 5e2b23c8c `catalog_uom_conversion` entity definition in the `catalog_items` pack (the row of the runbook Data load table) | `pilot_rollout_runbook_test.exs` (T4 Data load table matches the manifests; T7 a flipped File import value fails) | runbook table | no (deferred) |

Reading: of 15 (cause, test) pairs, 6 are selected today and 9 are deferred.
Both 5 Dec 14:53 pairs and the four pairs of the 4 Dec cause commit (cb8b9215c) that the table marks "yes" are selected today:
the map has caught up for "pack/definition changed -> shipped-process tests" (either the
T-4118 / T-4046 map did it, or the selector at the time of merge missed it; I cannot tell
which from the logs, so I do not claim the map fixed it).

## 3. (1) Guard kinds the map misses

All nine misses are guards that pin a SHAPE of the product from the outside. None of them
names the changed file, and none is reached by a textual reference chain from it:

1. **Exact key set of a response / document read** (PostingTest B-CHK-3, OpeningRouterTest
   O-READ-1, StockWorkbookImportTest T-WI-1). The change is in `lib/.../voice_post*.ex` or a
   router; the test reads the HTTP body. The reference graph reaches the test only by
   depth >= 3 or through `test/support/module_conn_case.ex` ("read by no test we can find").
2. **Completeness table of routes / routers** (TenantAuditorRoutesTest AC2,
   AssetStockIsolationTest I1). The change is a new router file mounted in `api_pipeline.ex`;
   the table is a hand list. The change set closes over more than 300 files, so the selector
   falls to a bounded set and defers the table. This is the guard kind that exists to fail on
   an addition, so a reference graph can never name it: it must be listed.
3. **Runbook table read from the pack/entity-definition files** (PilotRolloutRunbookTest
   T4/T7). The changed file is `priv/modules/*/entity_definitions/*.json`; the test reads
   `docs/runbooks/pilot-rollout.md` and the manifests through a computed path. Docs-path
   reads are not edges of the map.
4. **Shipped-process checks whose input is a pack the diff changed, in a module the diff did
   not "span"** (TenantOnboardingCheckTest SYS-READY). Selected for some diffs, deferred for
   others: it depends on the 160-file cap, not on the diff.
5. **Other / concurrency** (UpgradeHttpTest I4): a runtime property of the pack upgrade; the
   map cannot know it. Possibly a flake: it failed once in 4 runs, same file passes otherwise.

6. **Corpus check over data files** (UatToolingTest, the guard of `scripts/uat/tests/test_runner.py`). The
   changed files are scenario JSON under `test/uat/processes/`; the test reads them as text.
   The map has no edge from a data file to the test that scans the directory ("read by no
   test we can find"), so the test is deferred however small the diff is.

Common cause: the selector admits a candidate by closeness and fills a budget (160 files /
120 s per partition); a guard that is far from the diff is deferred whenever the diff is
large (a pack change always is: 11 to 28 files, 760 to 1640 related test files).

## 4. (2) Proposed "contract tests always run" list (input for a decision)

Rule: these files are added to the reserved set (never deferred, like the whole-tree scans of
T-2691) for any diff that touches `lib/`, `priv/` or `test/support/`. Sizing is a serial sum
of estimated minutes; the standard run runs 8 shards in parallel, so wall-clock added is lower.

| Test file | Guard kind | est. min | Evidence |
|---|---|---|---|
| `test/letflow/modules/stock/posting_test.exs` | exact key set | 1.6 | 6 Dec red |
| `test/letflow/routers/tenant_auditor_routes_test.exs` | router completeness | 1.5 | 5 Dec 09:03 red |
| `test/letflow/modules/stock/upgrade_http_test.exs` | pack upgrade | 0.9 | 4 Dec red (flake risk) |
| `test/letflow/modules/stock/posting_registration_test.exs` | shipped-definition count | 0.2 | 4 Dec red |
| `test/letflow/pilot_rollout_runbook_test.exs` | runbook table | 0.1 | 6 Dec red |
| `test/scripts/uat_tooling_test.exs` | scenario corpus check | ~1.0 (its moduledoc: "about a minute"; not in manifest) | 2 Dec red |
| `test/letflow/modules/stock/stock_workbook_import_test.exs` | exact key set | ~0.25 (not in manifest, selector default 15 s) | 4 Dec red |
| `test/letflow/release/tenant_onboarding_check_test.exs` | shipped-process | ~0.25 (default) | 4 Dec red |
| `test/letflow/production_tenant_onboarding_runbook_test.exs` | runbook table | ~0.25 (default) | 4 Dec red |
| `test/letflow/modules/fresh_tenant_shipped_active_test.exs` | shipped-process | ~0.25 (default) | 4 and 5 Dec reds |
| `test/letflow/modules/stock/stock_approve_tasks_test.exs` | shipped-process | ~0.25 (default) | 4 Dec red |
| `test/letflow/modules/assets/assets_approve_tasks_test.exs` | shipped-process | ~0.25 (default) | 5 Dec red |

Sum: about 6.8 min serial, 0.8 over the 6 min limit (the 5.8 of the other eleven plus 1.0 for
`uat_tooling_test`). The standard run uses 8 shards in parallel, so the wall-clock added is
lower, but the limit is stated serially. To fit: drop `upgrade_http_test` (0.9, a possible
flake, failed once in 5 runs) or run `uat_tooling_test` only when the diff touches
`test/uat/` or `scripts/uat/` (a path rule, which suits a corpus check; the map cannot see the
edge but a path can). The last six rows of the table (the 0.25 ones) are selected today for
pack changes; listing them makes that independent of the cap.

Not in the list because of cost: `test/letflow/modules/stock/opening_router_test.exs`
(1.8 min, exact key set, 6 Dec red) and `test/letflow/modules/asset_stock_isolation_test.exs`
(3.1 min, route inventory, 4 Dec red). Adding either breaks the 6 min limit further; the decision is
which one to trade for which (the key-set guard of opening_router is the same kind as
posting_test, so one key-set guard per module router may be enough only if both fail
together, which they did on 6 Dec). Re-measure the "default" rows from a fresh CI log before
deciding: the manifest is from run 43187797623 and is not authoritative.

## 5. Candidate: part (b) of T-4148 (docs/project-text-only diff skips web and full backend chunks)

Proposal as dropped by the PM on 6 Dec 06:50: the engine's `is_docs_path` plus a list of
files the suite reads classify a docs-only diff, and the checks step skips the web and full
backend chunks.

Facts:
- `engine/gitops.py` `is_docs_path`: `docs/` or `project/` AND `*.md` (or a docs image).
  `docs_only(paths)` is true only when every path qualifies, and an empty diff is not docs-only.
- The product has a docs path already: `scripts/ci_docs_only.sh` (docs-only PRs run static
  checks and the "docs tests", the subset of tests whose string literals name a docs path,
  `select` narrows it to tests naming the changed path, its basename or a parent directory,
  plus a smoke set).
- Tests that READ docs/project text and so can go red on a text-only diff (grep of
  `origin/main`, `test/`): 106 test files carry a `"docs/` literal. Examples that gate content:
  `pilot_rollout_runbook_test.exs` (the Data load table of `docs/runbooks/pilot-rollout.md`
  against the manifests and import functions, T4/T7), `four_eyes_default_off_docs_test.exs`
  (same runbook), `production_tenant_onboarding_runbook_test.exs`,
  `api/roles_matrix_parity_test.exs` (the fenced matrix of `docs/roles.md` against code),
  `docs/roles_on_flip_docs_test.exs`, `docs/roles_scoped_approvers_test.exs`,
  `ci_docs_only_test.exs`, `ci_backend_path_filter_test.exs`, `risk_tier/risk_tier_test.exs`.
  The readers of `docs/roles.md` by name (grep): `api/roles_matrix_parity_test.exs`,
  `docs/roles_scoped_approvers_test.exs`, `four_eyes_default_off_docs_test.exs`,
  `letflow_case_test.exs` and `pilot_rollout_runbook_test.exs`. `docs/roles_on_flip_docs_test.exs`
  is not one of them: it reads `docs/runbooks/scope-enforcement-on.md`. The task text's "two
  role files" is therefore not a closed set of two.
- Evidence that a docs diff can matter: 6ef4950db changed `docs/runbooks/pilot-rollout.md`
  together with tests, and the red it repaired (T4/T7) was exactly this runbook table.

Evaluation against the impact map:
- A map-based skip is NOT safe by itself: the map does not model docs reads (section 3, kind 3;
  PilotRolloutRunbookTest was deferred for 5e2b23c8c). A skip that trusts the map would skip
  the very tests a runbook edit can break.
- A skip keyed on `is_docs_path` is safe only if the docs-reading set is run instead of skipped.
  Safe form: skip the web chunk and the full backend chunks, and always run (a) the output of
  `ci_docs_only.sh files` (all docs-literal tests, not only `select`, because `select` matches
  by name and misses reads through `Path.join(@root, ...)` variables) and (b) the contract list
  of section 4 only if the diff also touches `priv/` or `lib/` (a pure `.md` diff cannot).
- `project/` text is the lab's own text (roles, skills), not read by the product suite; a
  `project/*.md` diff may skip everything. A `docs/*.md` diff must keep the docs-reader set.
- Risk if done as proposed: a runbook table edit lands without T4/T7, and the red appears only
  in the nightly, which is the exact class of this page.

Recommendation for the decision: adopt (b) only as "skip web + full backend, run the docs-reader
set", not as "skip all tests", and keep it separate from the contract list, since the two
address different misses (docs text vs response shape and completeness).
