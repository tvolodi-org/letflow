# Test audit B1: the product mix (Elixir) suite

Task T-4099, owner D-259 (5 Dec 2026). DOCS ONLY, ANALYSIS ONLY: no test is removed, merged or rewritten here; no suite was run.
Read at product `origin/main` of 5 Dec 2026 (no clone: `git -C product show/grep/ls-tree origin/main`). Raw material (manifest copy, file lists, the nightly shard log) is in the task folder `state/tasks/T-4099/` (`manifest.txt`, `disk.txt`, `man.txt`, `nl2.log`).

## 1. What was measured and from where

| Fact | Value | How it was obtained |
|---|---|---|
| Test files on main | 1882 (`*_test.exs` under `test/`) | `git ls-tree -r origin/main --name-only` filtered, saved in `disk.txt` |
| Files in the shard manifest | 1550, 32 partitions, estimated sum 24 572 s | `test/shard_manifest.txt` (columns: partition, path, weight in ms), summed by a script |
| Unlisted files (drift) | 332 on disk vs manifest (`comm -23 disk.txt man.txt`); 326 reported by the CI run of 4 Dec | manifest vs ls-tree; CI line `test_parallel: manifest drift: 326 test file(s) unlisted or stale` (nightly run 47248031253, shard 2/8 job 144756375722, `nl2.log`) |
| Stale manifest lines (file gone) | 0 | `comm -13` |
| Estimated per-partition load in the manifest | 757 to 841 s (max/min 1.11) | script over `shard_manifest.txt` |
| Real nightly run | shard 2/8: partition 7 "Finished in 1787.2 seconds (496.4s async, 1290.8s sync)"; the 8 shards ran 21 to 32 min (job start to end) | `nl2.log`; job start/end from `gh run view 47248031253 --json jobs` |
| Standard (bounded) CI run | shards 2:19 to 2:55 min (one 4:46), static job 7 min, whole run about 7.5 min | `gh run view 47465246739` (push of 5 Dec 02:03) |
| Nightly history | 8 scheduled runs 26 Nov to 4 Dec: 4 success, 4 failure; duration 28 to 68 min | `gh run list --event schedule` |

The manifest weights are "estimated ms" of an earlier run (its own header says so: `test/shard_manifest.txt:2`); they are not the 4 Dec timings. The only per-test timings available to this audit are the `--slowest 40 --slowest-modules 80` blocks of the nightly shard 2/8 log (`TEST_PARALLEL_EXTRA_ARGS`, `nl2.log:1086`), which cover partitions 6, 7 and 8 only: partition 5 printed no `Result:` line (`nl2.log:1288`) and no slowest block. So the per-test view below is one shard of eight, one night. UNVERIFIED for the other seven shards.

`state/lab-tests-durations.json` is the durations of the TEAM's python suite (keys `tests.test_bp_check...`), not the product mix suite; it was not used. The team's `tests-*.log` files are the same python suite. They give nothing about mix.

## 2. Slowest files and tests

### 2.1 By the manifest estimate (whole suite, 1550 files)

Top files (estimated s): `modules/stock/router_test.exs` 312; `scripts/demo_showroom_seed_test.exs` 226; `stock/voice_router_test.exs` 226; `stock/documents_router_test.exs` 225; `stock/voice_regression_test.exs` 206; `assets/card_import_test.exs` 201; `module_upgrade/fleet_test.exs` 201; `scripts/demo_upgrade_check_test.exs` 197; `assets/opening_import_test.exs` 195; `asset_stock_isolation_test.exs` 186.
The top 25 files carry 17.4% of the estimated time (script). By directory: `test/letflow/modules` 9026 s in 301 files (37%), `routers` 4632 s / 217, `entities` 1319 / 96, `engine` 1196 / 158, `identity` 823 / 49.

### 2.2 By the real log (nightly 4 Dec, partitions 6, 7, 8 of shard 2/8)

The 120 slowest tests printed (script over `nl2.log`) fall in 21 files and sum 1765 s. The largest by file:

| File | Tests in the top list | Seconds | Note |
|---|---|---|---|
| `modules/assets/card_import_test.exs` | 20 of 20 | 307 | every test 13.7 to 20.9 s (`nl2.log:1322-1341`) |
| `module_upgrade/fleet_test.exs` | 18 | 285 (module 325) | |
| `scripts/demo_upgrade_check_test.exs` | 8 | 265 (module 258) | |
| `ci_select_tests_test.exs` | 6 | 192 (module 470) | module total from the modules list |
| `modules/stock/receipt_tracking_test.exs` | 10 | 112 | |
| `modules/assets/count_print_router_test.exs` | 6 | 108 | |
| `modules/stock/instance_binding_test.exs` | 9 | 108 | every test 11.4 to 12.7 s (`nl2.log:1344-1352`) |
| `modules/stock/form_count_router_test.exs` | 7 | 95 | one test 42.7 s (R5 row cap, `nl2.log:1321`) |

The "Top 80 modules" blocks cover 89 to 94 percent of each partition's time, so the time is concentrated in about 25 files per partition.

## 3. Per-test setup cost (DB, tenants, realms, pack installs)

Direct evidence, read in the code and matched to the log:

* `CardImportTest` (`test/letflow/modules/assets/card_import_test.exs:38-52, 54-70`): a per-test `setup do` creates three OIDC realms (`S.setup_oidc!([:a, :b, :s])`), two committed tenants, seeds event types, and installs six modules into each (`org, catalog_items, locations, codes, stock, assets`), then two units. The file has 20 tests; every one of them takes 13.7 to 20.9 s in the log whatever it asserts (a "W2: a mode other than upsert is refused" test takes 14.1 s, `nl2.log:1339`). That pattern, same cost for trivial and non-trivial assertions, says the cost is the setup. Computed: 306.6 s module total, of which about 20 x 14 = 280 s is the setup (an inference from the equal timings; UNVERIFIED by a profile).
* `InstanceBindingTest` (`test/letflow/modules/stock/instance_binding_test.exs:36`): `setup do ctx = P.setup!([:a, :b])`, 9 tests at 11.4 to 12.7 s each, total 107.7 s. The same shape.
* `setup_oidc!` exists in two fixtures (`test/letflow/modules/assets/register_fixture.exs:27` and `test/letflow/modules/stock/stock_fixture.exs:27`), and 147 test files call a `setup_oidc!` or `setup!([` fixture (`git grep -l`). Only 63 files use `setup_all` at all (`git grep -l setup_all`). A committed tenant is a real Postgres schema with the tenant migrations; this is the dominant per-test cost in the module family.
* Not measured: the cost of a bare Ecto sandbox checkout (the DataCase `async: false` tests share one connection: `max_cases: 1` appears in partition 5's log header, `nl2.log` near line 1815), the cost of a pack install per module, the cost of a tenant migration run. A profile (`mix test --trace` with timestamps of the setup block, or `:telemetry` around `TenantFixture.provision_schema!`, `test/support/tenant_fixture.ex:1056`) is the way to get them: UNVERIFIED here.

The time split of the one fully reported partition: "496.4s async, 1290.8s sync" (`nl2.log`, partition 7): 72 percent of the time is in tests that cannot run concurrently, which is why more partitions, not more cores, are what shortens the run.

## 4. Duplicated and mirrored scenarios

* The assets and stock modules have 30 test files with the SAME base name (script: `comm -12` over the basenames of `modules/stock/` and `modules/assets/`): `count_freeze_test, count_print_router_test, count_scan_router_test, count_scan_test, count_sheet_router_test, count_sheet_test, counts_router_test, counts_test, document_print_router_test, document_print_test, documents_registration_test, documents_router_test, form_template_print_router_test, instance_binding_test, kinds_test, ledger_policy_test, module_start_route_test, opening_four_eyes_off_test, opening_four_eyes_scenario_test, opening_import_test, opening_posting_test, opening_router_test, opening_shape_test, pack_drift_test, posting_test, reversal_test, runbook_test, views_test, write_targets_route_test, xlsx_export_test`. Same name does not prove same scenario: the two modules have different documents. Their shared parts (the four-eyes rule, the two refusal shapes, tenant isolation, cross-tenant 404) are the candidates for one shared contract test run over both modules. Which assertions are the same is UNVERIFIED (not compared line by line).
* The same boilerplate appears in the test names themselves: "W1..W5 a refusal, nothing written", "IB-n cross-tenant", "R4 tenancy and scope" repeat in `card_import_test`, `instance_binding_test`, `form_count_router_test` (`nl2.log:1322-1349`). Each repeats the full setup per refusal.
* Tests of the scripts (`test/scripts`, 61 files, 18 of them unlisted) include several that start a subprocess (`ci_select_tests_test.exs:144,163,286`: `System.cmd("python3"/"bash")`) and the demo seed/upgrade checks, which are 197 to 258 s each.

## 5. Shard balance and manifest drift

* The manifest is well balanced on paper (757 to 841 s per partition, max/min 1.11, `shard_manifest.txt` weights), but 332 files (18 percent) are not in it. `scripts/test_parallel.sh:323-361` places an unlisted file by a hash of its path and prints `unlisted file X -> partition N`, and one `manifest drift: 326 ...` line "balance only, run scripts/test_shard_plan.sh --append". In shard 2/8 of 4 Dec the unlisted files (44 lines `unlisted file`, counted in the log) landed in partitions 5 to 8 (`nl2.log:1288 region`): partition 6 ran 1337 s of its top 80, partition 7 1671 s, partition 8 1399 s; partition 5 aborted without a result. The spread 1337 / 1399 / 1671 against an estimate of about 764 each is the drift plus the stale weights: UNVERIFIED how much is each.
* Unlisted clusters by directory (script over `disk.txt` minus `man.txt`): `definitions` 37, `modules/stock` 36, `test/letflow` root 33, `engine` 25, `platform_processes` 20, `routers` 19, `scripts` 18, `platform_functions/impl` 16, `platform_functions` 15, `modules/assets` 14, `security_probe` 11, `migrations` 10.
* Partition 5 ended without `Result:` (`nl2.log:1288`) with TenantSchemaReaper guard warnings from other test runs sharing the cluster (`nl2.log:1816-1822`). Cause not established from this log: UNVERIFIED.
* The nightly failed 4 of its last 8 runs. The failure causes were not analysed here (that is a failure audit, not a duration audit).

## 6. Candidates (no change made)

| # | Candidate | Evidence | Est. saving per nightly shard run | Risk |
|---|---|---|---|---|
| C1 | `CardImportTest`: move the three-realm, two-tenant setup to `setup_all` (committed, dropped at the end), keep a per-test `on_exit` only for the rows a test adds | section 3, 20 tests x about 14 s | up to about 270 s of one partition | tests write rows into shared tenants: leakage between tests, needs per-test cleanup or unique keys; a refusal "nothing written" assertion must count against its own baseline |
| C2 | `InstanceBindingTest`, `FormCountRouterTest`, `ReceiptTrackingTest`, `CountPrintRouterTest`: same, grouped setup | rows in 2.2 | about 80 to 100 s each (inference from equal timings) | same as C1; the `async: false` modules already run one at a time, so no new race |
| C3 | One shared "two committed tenants with the stock and assets packs installed" template per partition (a template schema cloned for each file) | 147 files call the setup, two near-identical fixtures | unknown: needs the provision cost (UNVERIFIED) | a cloned schema must stay in step with tenant migrations; INV-1 evidence must not be weakened |
| C4 | Fold the 30 same-name stock/assets pairs: one contract test for the shared rules, the pair keeps only its own rules | section 4 | unknown (not compared) | loses a per-module failure signal if done carelessly; needs a line-by-line comparison first |
| C5 | Run `scripts/test_shard_plan.sh --append` (332 files) and refresh the weights from a fresh run | section 5 | evens partitions 6 to 8 (1337 to 1671 s observed): the nightly wall time falls to the slowest partition; an estimate needs all eight shards, UNVERIFIED | none for coverage; the manifest is balance only |
| C6 | `ci_select_tests_test`, `fleet_test`, `demo_upgrade_check_test`, `demo_showroom_seed_test` (192 to 470 s each): move the subprocess-heavy ones to the nightly only or split them | section 2.2 | up to about 1000 s of partition time | the standard run keeps the selector fail-closed pins (`ci_select_tests_test` B5/B6); a split must keep them in the standard plan |
| C7 | The single 42.7 s test "R5 row cap 999 lines print as pdf" (`form_count_router_test.exs:311`): build the rows by one insert, not 999 requests (check how the lines are made) | `nl2.log:1321` | about 35 s | low; the row cap rule must stay asserted |

Minutes saved: C1 + C2 together are worth about 450 s of partition time of shard 2/8 (inference), so about 8 minutes of one partition; the wall time of the shard is set by its slowest partition (1787 s), so the shard gains only if the removed time is on that partition: partition 6 (C1, C2) is not the slowest one (partition 7 is). The honest estimate for the nightly is therefore a smaller number than the sum, and cannot be fixed without a re-balance (C5) first. All numbers are estimates from one night of one shard.

Measure before and after as the owner asked: the nightly "Finished in" per partition and the job duration of the same eight shards, on the same set of files and a fresh manifest.

## 7. Coverage or mutation tools

None. `git grep` of `mix.exs` and `.github/workflows` for `excoveralls`, `muzak`, `exmutation`, `test_coverage` and `--cover` found nothing on origin/main. Candidates here therefore come from timings and reading, not from coverage or mutation evidence; whether a test is redundant (C4) is UNVERIFIED.

## 8. What this page does NOT show

* Timings of the 7 shards other than 2/8, of partition 5 (aborted) and of any run besides the nightly of 4 Dec.
* The cost of a bare sandbox checkout, a tenant migration or a pack install (no profile; only the per-test totals).
* Whether the stock and assets same-name tests assert the same things, and which assertions are covered twice.
* Which tests are redundant by coverage or mutation (no tool exists).
* Why partition 5 produced no result, and why 4 of the last 8 nightlies failed.
* The web, mobile, python (team) and browser e2e suites: only the mix suite is here.
* Any effect of a change: nothing was changed and no suite was run.
