# Test audit (A): the lab suite (engine tests)

Task T-4098, owner D-259 (5 Dec 2026). **Analysis only: no test was removed, merged or rewritten, no
suite was run.** Everything below is read from logged data. The suite audited is the engine's python
suite in the team repository (`/home/tvolodi/dev/ai-dala/letflow-team/tests/`, 28 files, 61,067 lines
by `wc -l tests/*.py`), not the product's `mix test` suite.

## Sources and how numbers were computed

| Source | Used for |
|---|---|
| `state/lab-tests-durations.json` (written 5 Dec 2026 07:31): `shards` (2 entries) and `tests` (3,534 entries, seconds per test) | all timing numbers; sums and shares computed with a python script over the `tests` map (file = 2nd dotted part of the test id, class = 2nd+3rd) |
| `state/tasks/*/runs/tests-*.log`: 4,556 logs, all modified within 60 days (`os.path.getmtime`) | failure counts: a regex `^(FAIL|ERROR): <test> (<class>)` per log, one count per log (a test counted once per log) |
| `sqlite3 -readonly state/team.db`, table `runs` (step, status, started) | run verdicts per step in the last 60 days |
| `git log` / `git rev-list --count --since=30.days` in the team repository | churn of tests and engine modules (the repository starts on 2026-10-20, so it is 46 days old: see section 4) |
| `tests/test_engine.py` (47k+ lines), `Base.setUp` at line 212-260 | fixture cost |

Total of the per-test times: **5,020.8 s** (3,534 tests). The two shards report `run` 2,496.5 s and
2,529.6 s (`shards[0]`, `shards[1]`), sum 5,026 s: the per-test times add up to the shards' work, so the
numbers are consistent. Wall time of the suite is therefore about 42 min (the task text says ~40).

## 1. Time by file and class

**Shard balance.** 2,496.5 s against 2,529.6 s: a difference of 33 s (1.3 %). Balance is not a problem.

**By file** (28 files; the "top 20 files hold 99.9 %" figure is true but meaningless because the whole
suite is only 28 files; the real concentration is in one file):

| File | Seconds | Share | Tests |
|---|---:|---:|---:|
| test_engine | 4,300.7 | 85.7 % | 2,894 |
| test_lf_checks | 191.5 | 3.8 % | 100 |
| test_uat_browser | 133.5 | 2.7 % | 113 |
| test_heavy_slots | 70.4 | 1.4 % | 40 |
| test_lab_suite | 65.0 | 1.3 % | 31 |
| test_nightly_realm | 60.9 | 1.2 % | 56 |
| test_heavy_wait | 49.8 | 1.0 % | 20 |
| test_lab_tests | 42.2 | 0.8 % | 26 |
| test_go_day_checks | 28.9 | 0.6 % | 24 |
| test_steptmp | 23.3 | 0.5 % | 20 |
| the other 18 files together | about 55 | 1.1 % | |

**By class** (370 classes in total; the 20 slowest hold 44.0 % of the time):

| Class | Seconds | Tests | Mean s |
|---|---:|---:|---:|
| test_engine.PromiseAnchorTests | 498.7 | 79 | 6.31 |
| test_engine.UatSmokeTests | 436.1 | 175 | 2.49 |
| test_engine.RetroMetricsTests | 325.8 | 75 | 4.34 |
| test_engine.ExceptionsTests | 137.8 | 178 | 0.77 |
| test_uat_browser.ScriptTests | 126.5 | 52 | 2.43 |
| test_engine.FlowTests | 76.3 | 32 | 2.39 |
| test_engine.ChangesFeedTests | 59.2 | 26 | 2.28 |
| test_engine.UatCommandTests | 55.4 | 47 | 1.18 |
| test_lf_checks.FastTierTests | 48.8 | 19 | 2.57 |
| test_engine.TestTrunkCheck | 47.2 | 10 | 4.72 |

**Shape of the tail.** The distribution is wide, not a few giants: top 50 tests = 12.2 % of the time,
top 100 = 19.1 %. In `test_engine` the percentiles are p10 0.53 s, p25 0.64 s, p50 0.88 s, p75 1.61 s,
p90 3.26 s, p95 4.98 s. 1,466 tests take over 1 s and hold 3,903 s (77.7 % of the suite); only 365 tests
take under 0.1 s (8.5 s in all).

**Top 50 tests** (seconds; the file prefix `tests.` dropped; the first 15 then the rest in the log order of the source):

1. test_engine.UatSmokeTests.test_the_smoke_plays_its_legs_when_another_smoke_holds_the_lock 33.9
2. test_heavy_wait.SuiteEnvTests.test_the_tests_the_gate_found_red_are_green_with_the_environment_of_the_step 32.0
3. test_lab_tests.ShardRunnerTests.test_a_shard_over_its_time_limit_is_stopped_and_reported 30.1
4. test_engine.PageStyleTests.test_the_tracks_of_the_tree_may_not_grow_with_the_content 22.2
5. test_heavy_slots.WebShimTests.test_every_heavy_script_of_the_product_takes_a_slot 18.4
6. test_engine.PromiseAnchorTests.test_the_promise_of_the_repository_survives_a_measurement_that_lost_the_judgement 15.5
7. test_lf_checks.GuardTests.test_the_load_guard_waits_and_is_bounded 15.3
8. test_lab_suite.LabSuiteInheritanceTests.test_the_launcher_and_the_suite_take_one_slot_of_the_pool 15.2
9. test_lab_suite.LabSuiteInheritanceTests.test_a_stale_marker_is_not_believed 15.1
10. test_engine.UatSmokeTests.test_the_designer_files_of_the_pilot_are_pilot_paths 14.6
11. test_engine.FlowTests.test_experiment_splits_tasks_between_models_and_metrics_compare_them 14.6
12. test_engine.MixSlotTests.test_a_waiting_step_lends_its_command_slot 13.7
13. test_uat_browser.ScriptTests.test_the_state_is_removed_after_a_timeout 13.1
14. test_uat_browser.ScriptTests.test_the_lock_is_released_after_a_failure 13.1
15. test_engine.PromiseAnchorTests.test_a_promise_whose_change_is_not_live_travels_to_the_next_retro 12.6
16. test_go_day_checks.GoDayChecksTests.test_two_runs_at_the_same_time_do_not_take_each_others_tree 12.5
17-50. (same file, sorted by seconds; the exact split was not counted, most of them are `PromiseAnchorTests` / `RetroMetricsTests` promise tests of 7.9-12.4 s each, the others include) `UatSmokeTests` (11.96, 8.89), `LandRedMainTests` 11.7, `RetentionTests` 10.2, `TestTrunkCheck` (9.3, 8.4, 8.1), `CommandPoolTests` 8.2, `LiveParameterTests` 8.8, `TestDiffScope` 7.9, `test_nightly_realm.FixedNightlySetTests` 8.0.

The sleep-bound tests (names with "waits", "bounded", "timeout", "lock") sit in `test_lab_tests`,
`test_lab_suite`, `test_heavy_*`, `test_uat_browser`, `test_lf_checks`: a bound is waited out in real time.
`time.sleep(` or `sleep(` appears 41 times in `test_engine.py`, 15 in `test_uat_browser.py`, 11 in `test_heavy_slots.py`
(grep -c). Whether a test's seconds are sleep or fixture is **not** visible in the durations file (UNVERIFIED per test).

## 2. Repeated fixture and setup cost

**Base.setUp** (`tests/test_engine.py:212-260`) runs for every test of every class derived from `Base`
(`grep -c "^class .*(Base)\|(ShellWorkflowTests)\|(RetroMetricsTests)"` gives 190 classes; `grep -c "def setUp("` gives 137 in the file). Per test it: makes a temp dir, runs `git init` on a product, commits, copies
the whole instance template (`shutil.copytree(instance_template(), ...)`), removes the copied product, runs `git clone`,
rewrites `team.toml` and `goal.md`, commits the instance, builds an `Engine` and a store (a sqlite database), and starts mock patches. That is at least five git
subprocesses and a tree copy per test. The template is already built once per process (T-3379): the remaining cost is the per-test copy, the clone and the commits.

**Measured floor.** The fastest decile of `test_engine` tests takes 0.53 s or less (p10), and the median is 0.88 s. If the
body of those tests is negligible the setUp floor is about 0.5 s per test. Estimate (**UNVERIFIED**: the
durations file does not split setUp from body): 2,894 tests x 0.5 s = about 1,450 s, i.e. ~29 % of the suite is
setUp. The setUp could be measured exactly by running one file once with a timer around `setUp`; this task was forbidden to run the suite.

**Candidates to share** (none is a change made here):

| Candidate | Where | Idea | Saving (estimate) |
|---|---|---|---:|
| Product + clone built once per class, copied per test | `Base.setUp` lines 224-239 | build `src-product` and its clone in `setUpClass`, then `copytree` it per test (one copy instead of init+commit+clone+commit) | 0.2-0.3 s x 2,894 = 580-870 s of work (5-7 min wall on 2 shards). UNVERIFIED |
| Pure-function classes using `Base` for no reason | e.g. `ExceptionsTests` (178 tests, median 0.76 s) | classes that only read the store need no git; use a store-only base | up to 178 x 0.4 = 70 s. UNVERIFIED |
| `UatSmokeTests.setUp` (`tests/test_engine.py:26644` area: its own `mkdtemp`, `git init` of a product) | 175 tests, median 2.03 s | one product tree for the class, per-test `git worktree` or copy | 175 x ~1 s = ~175 s. UNVERIFIED |
| `test_uat_browser.ScriptTests` (52 tests, 126.5 s, two of them 13.1 s each) | | the two ~13 s tests wait out a real timeout: inject a short bound | ~20 s |
| The three ~30 s tests of rows 1-3 above | `UatSmokeTests`, `ShardRunnerTests`, `SuiteEnvTests` | the bound they wait out is a parameter: pass a small value | ~90 s |

## 3. Near duplicates and clusters

**Cluster A (certain, measured): inherited tests run twice.** `class PromiseAnchorTests(RetroMetricsTests)`
(`tests/test_engine.py:47188`; `RetroMetricsTests` starts at line 5425). Python's unittest collects the
tests of the base class in the subclass too. In the durations file 75 test names appear under both classes
(`PromiseAnchorTests` has 79 tests, 4 of its own). The second copy costs **325.6 s of work**
(computed: for every method name present in two classes, the sum minus the maximum), i.e. **6.5 % of the whole
suite, about 163 s of wall time per shard**. Proposed merge: move the helper methods (`a_commit_at`, ...) into a mixin that
does not subclass `TestCase`, or subclass `ShellWorkflowTests`, so the 75 inherited tests run once. Nothing
protects less: the same assertions run in the base class.
Note the extra copy is not harmless: `PromiseAnchorTests.test_a_promise_that_travels_keeps_its_finding` takes 11.9 s
against 8.8 s in `RetroMetricsTests`, because the subclass setUp is heavier.

**Cluster B (same cause, small).** The same name appears in several classes in 19 more cases (94 duplicated
names in all, 343.3 s extra in all, 17.7 s after cluster A): `ControlReportTests` and `MainRedTests` (7 names, 4.5 s),
`OutsideDiffChangeTests` and `OutsideDiffLabTests` (2, 2.1 s), `BoundDeathTests`, `ChunkLogFindingTests`,
`InboxRepeatRowsTests`, `OutsideDiffFailureTests`, `SuiteRunTests`, `UnseenNoteFailsTests` (one name in six classes, 3.7 s),
`ExceptionsTests` / `MainRedTests` / `UatCommandTests` (1.7 s), and eight pairs of under 1 s. The probable cause is the same
(a class that inherits another test class); the saving is 17.7 s only: low priority.

**Cluster C (candidates, not measured by a tool).** The test names of `PromiseAnchorTests` / `RetroMetricsTests` repeat one theme (a promise
"travels", "stays open", "is judged", "is replaced", "takes the place of") in ~25 tests of 8-12 s each; each test builds a retro, a database of runs and a promise
file. Proposed: one parametrised test over a table of (promise, window, expected verdict). I could not
verify that the assertions are equal without reading each body; **UNVERIFIED**: treat as a reading task for the owner's next step. Potential: 25 tests x ~9 s = ~225 s of the 499 s class, if the setup is shared per class.

**No coverage or mutation tool exists in the lab.** `python3 -c "import coverage"` gives `ModuleNotFoundError`, and
`grep -rn "coverage\|mutmut" project/scripts/*.sh engine/*.py` finds only the words "BP coverage" and a comment in `lf.sh:15` about deferred
coverage (nothing runs a line-coverage tool). So no claim in this page is backed by line coverage, and
"covers code" is by name matching only (section 4).

## 4. Failed tests in the last 60 days versus never-failed tests

**Runs table** (`sqlite3 -readonly state/team.db`, `runs` with `started` in the last 60 days, step `tests`):
PASS 694, FAIL 331, ERROR 19, STOPPED 48, NEEDS_INPUT 6, no status 12. Step `checks`: PASS 2,758, FAIL 665, STOPPED 32, no status 15.
So **about 32 % of the `tests` runs are not PASS** (331+19 = 350 of 1,104 runs; computed as (FAIL+ERROR)/total).

**Logs**: of the 4,556 `tests-*.log` files modified in the last 60 days, 315 contain a `FAIL:`/`ERROR:` line, with 582 distinct failing tests.
The most frequent (count of logs, number of distinct tasks that saw it):

| Logs | Tasks | Test |
|---:|---:|---|
| 108 | 18 | test_engine.LabGateBudgetTests.test_the_budget_of_the_suite_fits_the_load_of_the_host |
| 105 | 39 | test_pin_check.PinCheckTests.test_a_file_that_gets_a_slot_runs_in_it |
| 105 | 39 | test_pin_check.PinCheckTests.test_a_file_that_did_not_get_a_slot_is_queued_and_not_red |
| 76 | 34 | test_lab_suite.LabSuiteInheritanceTests.test_the_launcher_and_the_suite_take_one_slot_of_the_pool |
| 68 | 33 | test_lab_suite.LabSuiteInheritanceTests.test_a_stale_marker_is_not_believed |
| 67 | 33 | test_lab_suite.LabSuiteInheritanceTests.test_the_suite_under_the_launcher_runs_with_one_slot_of_the_pool |
| 68 | 14 | test_uat_browser.ScriptTests.test_a_runtime_directory_that_links_into_the_instance_is_not_used |
| 66 | 19 | test_scenario_drift.ScenarioDriftTests.test_t2303_drift_is_caught |
| 66 | 17 | test_uat_browser.ScriptTests.test_the_saved_state_is_mode_0600_and_outside_the_repositories |
| 64-65 | 13-14 | test_uat_browser.LoginScriptTests (several), test_suite_guard, test_whole_set_backtest.BacktestScript (several) |

**Reading.** The same few tests fail in dozens of logs of different tasks: the slot/launcher tests of
`test_pin_check`, `test_lab_suite`, `test_heavy_slots` (host-load and slot-pool dependent), and the
browser-script and backtest tests (ERROR, many at once: the signature of a missing prerequisite or a broken module import
rather than 14 unrelated defects). These are flaky or environment-dependent by this shape (the same test red in 33-39
different tasks); the cause per test is **UNVERIFIED** (the logs were counted, not read one by one). T-4086's
KillTree race is one such class. These tests are the opposite of candidates for the extended-only set: they
are failing often, so first stabilise them; moving a flaky test to "extended only" hides it.

**Tests that never failed.** 582 distinct failing tests out of 3,534 means about **2,950 tests (83 %) never failed in
the 4,556 logs of the window** (3,534 - 582, computed; test ids in older logs with another naming are not matched, so this is an upper bound).
**"Cover code untouched in 90 days" cannot be measured**: the team repository's first commit is 2026-10-20
(`git log --reverse`), 46 days ago, so no file is 90 days old. Replaced with 30 days: of 115 `engine/*.py` modules,
only 4 have no commit in 30 days (`__init__`, `diagram`, `evidence`, `promote`); the engine is moving fast, nearly everything is
touched. `tests/test_engine.py` alone has 294 commits in 30 days. Without a coverage tool the mapping test -> module is by name
(count of word references to the module in `test_engine.py`: `diagram` 2, `evidence` 19, `promote` 15). Candidates for the
EXTENDED-ONLY set of T-4065, in this order (all UNVERIFIED until a coverage run):
1. the tests that reference only `diagram`, `evidence`, `promote` (few; small saving);
2. the 11 small standalone files untouched since 22-26 Nov (`test_bp_check`, `test_migration_version_check`, `test_oversight_numbers`, `test_pgjanitor`, `test_security_fail_classes`, `test_heavy_slots` 28 Nov): together under 15 s, so even that set saves little;
3. the long real-time waiters of section 2 (they are slow, not low value).
The honest finding: the time is in the engine tests that never fail and are in the middle (0.5-3 s each, 937 tests of 1-3 s = 1,517 s), so the saving
comes from the **setUp** and the **duplicate class**, not from a standard/extended split of whole files.

## 5. Estimate: minutes saved per suite and the risk

Minutes of work are for the two shards together; wall is about half of that.

| Group of change | Work saved | Wall saved | Risk (what a merge could stop protecting) |
|---|---:|---:|---|
| 1. Stop running the 75 inherited tests twice (cluster A) | 325.6 s (5.4 min) | ~2.7 min | None for the assertions (the same tests stay in `RetroMetricsTests`); check that the 4 own tests still run. Measured, not estimated |
| 2. Cluster B names in several classes | 17.7 s | ~0.15 min | None, same cause |
| 3. Bound-waiting tests take a small injected bound (rows 1-3, `ScriptTests` x2, lab-suite x2) | ~120-150 s | ~1.2 min | The test then no longer proves the real bound; keep one real-time instance in the extended set. UNVERIFIED |
| 4. Shared product/clone in `Base.setUp` | 580-870 s | 5-7 min | Tests that mutate the product clone may leak state into a neighbour: the copy per test must stay; UNVERIFIED (needs a setUp timing) |
| 5. Store-only base for read-only classes | up to 70 s | ~0.6 min | A test that needed git by an accident would fail loudly, not silently |
| 6. Parametrise the ~25 promise-theme tests (cluster C) | up to ~225 s | ~1.9 min | The table can hide a case; each row must keep its own name. UNVERIFIED |
| 7. Move the flaky slot/launcher tests out of the standard set | ~100 s | ~0.8 min | Not recommended before they are stabilised; they guard the heavy-slot pool |
| Total (1-6) | ~1,340-1,690 s | **about 11-14 min of ~42** | |

The total is a sum of independent estimates, only line 1 and 2 are measured; the largest line (4) is an estimate from p10 of the
durations. Success is measured by the same durations file after the change (sum of `tests`, and `shards[*].run`).

## What this page does NOT show

- The product's own test suite (`mix test`, the web suite): only the lab's python suite.
- Setup time versus body time per test: the durations file has one number per test. The 0.5 s setUp floor is inferred from p10.
- Line or branch coverage and mutation score: no tool exists in the lab (section 3). "Never failed" is not "not needed".
- Whether the assertions of cluster C are really equal: names only were read.
- The cause of each frequent failure: logs were counted, not read one by one; flaky versus real is by shape only.
- A 90-day history: the repository is 46 days old.
- Tests of the 4,556 logs that failed under a name the regex does not match (collection errors, crashes of the runner).
