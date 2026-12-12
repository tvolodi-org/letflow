# CI flake record, 29 Nov - 6 Dec 2026, and options to cut the flakiness of Backend shard 7/8

Input for the owner. Nothing here is built. Everything below was re-derived on 2026-12-06 (read ~06:40-07:30 UTC,
revision of the trunk: `origin/main` at `970535c77`) from ONE read of the CI API, so the counts agree with each other:

```
gh -R tvolodi-org/letflow run list --workflow CI --limit 1000 --json databaseId,event,conclusion,createdAt,attempt,headBranch
gh api repos/tvolodi-org/letflow/actions/runs/<id>/attempts/<n>/jobs        # every attempt of every run with attempt > 1 or a failure
gh api --allow-escape-sequences repos/tvolodi-org/letflow/actions/jobs/<job id>/logs   # every failed job, every attempt
```

The list holds runs created 2026-11-29 04:19 UTC to 2026-12-06 06:20 UTC (1000 runs, the whole last 7 days). 60 runs had a
failed attempt 1 (22 runs have more than one attempt); the logs of all 102 failed non-aggregator jobs of all their
attempts (75 shard legs, 24 "Detect changed paths", 3 "static checks") were read; the aggregator job "Backend gate" only
repeats them.

## 1. What was read

| Class | Runs in window | Final result: failure | Attempt 1 failed, rerun passed |
|---|---|---|---|
| extended (`workflow_dispatch` 16, `schedule` 6) | 22 (12 success, 9 failure, 1 cancelled) | 9 | 3 |
| `pull_request` (branch) | 355 | 14 (+1 cancelled) | 2 |
| `merge_group` (queue) | 346 | 30 | 0 |
| `push` to main | 277 | 0 | 2 |

53 runs ended in failure, 7 more failed on attempt 1 and passed on a rerun: 60 runs with a red attempt 1.

## 2. Not flakes, left out of the per-test reading

- 24 of the 30 failed `merge_group` runs (30 Nov 13:20 to 6 Dec 03:54 UTC) fail ONLY `Detect changed paths`, with the
  log line "main full CI red (since 6ef4950...): the merge queue is stopped until a fix lands". That is the gate refusing
  a queue entry because main itself was red; it says nothing about a test. They are not in the table in 3.
- A test that fails the same way on the rerun, and again on the next run of the same branch, is a red of that change, not
  a flake. The column "rerun" of the table in 3 shows it (`rerun failed: same test`).

## 3. Per run: the 36 failed runs that are not "main red"

One row per run. "Rerun" is read from the attempts API: attempt 2 of the same run. `queue` = merge_group entry (the
three Admission rows are the same PR entry queued three times). Legs are `shard number: test`; the full test names are
in the logs of the run.

| Run | UTC (month-day) | Event | Branch | Failing legs of attempt 1 | Rerun (attempt 2) |
|---|---|---|---|---|---|
| 46320836886 | 11-29 23:00 | pr | team/T-3024 | 8: ScheduledJobSweep S7 | rerun failed: same test |
| 46360806743 | 11-30 05:37 | pr | team/T-3411 | 2: EntityParentLockOrder E2d/E4x | rerun failed: same test |
| 46365185112 | 11-30 06:16 | pr | team/T-3026 | 3: EntityParentLockOrder E2d/E4x | rerun failed: same test |
| 46394590974 | 11-30 09:52 | schedule | main | 6: partition crash | rerun passed |
| 46423387213 | 11-30 12:56 | push | main | 6: no test named | rerun passed |
| 46483653752 | 11-30 18:22 | pr | team/T-3441 | 2: StampOpenerScan T-11; 7: LedgerReplay T-SEC-3 | rerun failed: same test |
| 46484614363 | 11-30 18:28 | queue | q/pr-5286-fc317db8 | 7: Admission T-3465 | no rerun (final: failure) |
| 46486777531 | 11-30 18:39 | queue | q/pr-5286-fc317db8 | 7: Admission T-3465 | no rerun (final: failure) |
| 46489295570 | 11-30 18:53 | queue | q/pr-5286-fc317db8 | 7: Admission T-3465 | no rerun (final: failure) |
| 46648628253 | 12-01 12:41 | pr | team/T-3095 | 3: PermissionMatrix T1b; 4: StampOpenerScan T-11; static checks + isolated tails | rerun failed: same test |
| 46702698176 | 12-01 17:24 | schedule | main | 4: ProductionTenantOnboardingRunbook R2 | no rerun (final: failure) |
| 46709080120 | 12-01 17:57 | dispatch | main | 4: ProductionTenantOnboardingRunbook R2; 6: EntitiesWriteTypeAccess T5; 7: partition crash | no rerun (final: failure) |
| 46715012706 | 12-01 18:27 | dispatch | main | 3: no test named; 4: ProductionTenantOnboardingRunbook R2; 7: RecordTriggerBacklogEngine E1 | no rerun (final: failure) |
| 46847188378 | 12-02 09:03 | pr | team/T-3567 | 4: FormCountRouter R5 | rerun failed: same test |
| 46987822940 | 12-02 22:43 | schedule | main | 6: EntitiesWriteTypeAccess T5; 7: UatTooling the unit tests of the UAT to | no rerun (final: failure) |
| 46996273188 | 12-02 23:37 | pr | team/T-3662 | 5: UatTooling the unit tests of the UAT to | rerun failed: same test |
| 47036300972 | 12-03 04:34 | pr | team/T-3568 | static checks + isolated tails | rerun passed |
| 47248031253 | 12-04 01:59 | schedule | main | 1: StockWorkbookImport T-WI-1; 2: UpgradeHttp I4; 3: AssetStockIsolation I1; 4: ProductionTenantOnboardingRunbook R9, PostingRegistration B-REG-2; 5: FreshTenantShippedActive FT-1, StockApproveTasks T5/T6b, StockApproveTasks T1; 8: TenantOnboardingCheck SYS-READY a stock draft is r | no rerun (final: failure) |
| 47420575578 | 12-04 20:38 | pr | team/T-3788 | 2: Router route table fifteen routes a; 3: RecordsScopeAllScan T-W17; 8: ExamAuthoring T-14 | rerun failed: same test |
| 47480673660 | 12-05 04:49 | pr | team/T-2849 | 6: CredentialCallers T-SEC-3f | rerun failed: same test |
| 47502219630 | 12-05 09:03 | schedule | main | 6: TenantAuditorRoutes AC2 | no rerun (final: failure) |
| 47531487883 | 12-05 14:36 | push | main | 8: QueryCursorFieldGrants T6 | rerun passed |
| 47533031794 | 12-05 14:53 | dispatch | main | 4: AssetsApproveTasks AA-3, AssetsApproveTasks AA-1; 5: FreshTenantShippedActive FT-1 | no rerun (final: failure) |
| 47541120684 | 12-05 16:17 | pr | team/T-3802 | 2: G01MatrixShard1 route x role x tenant x shap | rerun failed: other test |
| 47554280993 | 12-05 18:32 | pr | team/T-3802 | 2: G01MatrixShard1 route x role x tenant x shap | rerun passed |
| 47555348120 | 12-05 18:43 | queue | q/pr-5535-74dfc897 | 2: G01MatrixShard1 route x role x tenant x shap | no rerun (final: failure) |
| 47556640886 | 12-05 18:56 | queue | q/pr-5535-74dfc897 | 2: G01MatrixShard1 route x role x tenant x shap, G01MatrixShard3 route x role x tenant x shap | no rerun (final: failure) |
| 47557893369 | 12-05 19:09 | queue | q/pr-5535-be66a459 | 2: G01MatrixShard1 route x role x tenant x shap, G01MatrixShard3 route x role x tenant x shap | no rerun (final: failure) |
| 47559592698 | 12-05 19:26 | pr | team/T-3802 | 2: G01MatrixShard2 route x role x tenant x shap | rerun failed: other test |
| 47588030172 | 12-06 00:29 | pr | team/T-3627 | 2: OpeningRouter O-READ-1; 7: Posting REQ-903 | rerun failed: same test |
| 47589778800 | 12-06 00:49 | dispatch | main | 6: PilotRolloutRunbook T7, PilotRolloutRunbook T4; 7: Posting REQ-903; 8: OpeningRouter O-READ-1 | no rerun (final: failure) |
| 47597013330 | 12-06 02:12 | dispatch | team/T-4149 | 4: ScriptRulesFvd R5 | rerun passed |
| 47598273530 | 12-06 02:27 | pr | team/T-3627 | 2: OpeningRouter O-READ-1; 7: Posting REQ-903 | rerun failed: same test |
| 47599936412 | 12-06 02:46 | dispatch | main | 7: ParallelWatchdogOrphan success: pipe is released pr | rerun failed: other test |
| 47606845861 | 12-06 04:10 | dispatch | main | 3: CachedPlans R6-A2/B2 | rerun passed |
| 47613044162 | 12-06 05:25 | pr | team/T-3802 | 2: G01MatrixShard1 route x role x tenant x shap, G01MatrixShard2 route x role x tenant x shap | rerun failed: same test |

## 4. Per shard and per test

Failing legs of attempt 1 (54 legs), by shard: shard 2 = 13, shard 7 = 11, shard 4 = 8, shard 6 = 7, shard 3 = 6,
shard 8 = 5, shard 5 = 3, shard 1 = 1.
Shard 7 by class: 5 extended, 3 pull_request, 3 queue. Shard 2 is mostly one branch (T-3802) and one queue entry (pr-5535)
failing `G01Matrix*` in 9 pull_request and 3 queue legs: a red of that change, not a flake.

Of the 7 runs that passed on rerun, none is in shard 7: ScriptRulesFvdTest R5 (shard 4), QueryCursorFieldGrantsTest T6
(shard 8), CachedPlansTest R6-A2/B2 (shard 3), G01MatrixShard1 (shard 2, PR), two shard-6 legs (a partition crash and a leg
with no test named) and one "static checks" job. Of the 11 first-attempt legs of shard 7, 4 failed again on attempt 2: PostingTest B-CHK-3 (2 runs) and LedgerReplayTest
T-SEC-3 with the same test (real reds of a branch), and run 47599936412 with a DIFFERENT test (watchdog orphan on attempt 1,
E1 on attempt 2: two timing tests in a row). 3 more were the same queue entry queued three times, 4 were extended runs with
no rerun.

Per test (attempt-1 legs; only tests with a timing or log-sharing cause, or more than one leg):

| Test | Shard | Legs | Where | Reading |
|---|---|---|---|---|
| G01MatrixShard1/2/3Test (the ratchet) | 2 | 6 + 2 + 2 | 3 pr runs, 3 queue runs of T-3802 / pr-5535 | a red of the change; the failing matrix shard moves between attempts |
| AdmissionTest T-3465 nine requests of one company | 7 | 3 | one queue entry, 30 Nov 18:28-18:53 | the same entry three times, not a rerun |
| PostingTest B-CHK-3 | 7 | 3 | T-3627 pr x2, main dispatch 6 Dec 00:49 | repeats on rerun and on main: a red, not a flake |
| ProductionTenantOnboardingRunbookTest R2 (and R9) | 4 | 3 (+1) | main, 1 Dec 17:24-18:27 | three runs in 1 h: a pin that was red on main |
| EntitiesWriteTypeAccessTest T5 | 6 | 2 | main, 1 and 2 Dec | two scheduled/dispatch runs |
| FreshTenantShippedActiveTest FT-1 | 5 | 2 | main, 4 and 5 Dec | two runs |
| RecordTriggerBacklogEngineTest E1 | 7 | 2 legs (1 Dec 18:27 attempt 1; 6 Dec 02:46 attempt 2) | main dispatch | known case, fixed by #5552 on 6 Dec after the second leg |
| TestParallelWatchdogOrphanTest "pipe is released promptly" | 7 | 1 | main dispatch 6 Dec 02:46, attempt 1, job 145925644721 | known case; the log carries the load at the failure, see 5 |
| QueryCursorFieldGrantsTest T6 | 8 | 1 | push to main 5 Dec 14:36, attempt 1, job 145709556426; rerun passed | known case: the 3-letter needle on a random cursor (repair in T-4127) |
| ScriptRulesFvdTest R5 | 4 | 1 | dispatch of T-4149, 6 Dec 02:12, attempt 1, job 145916356821; rerun passed | known case, shard 4 |
| CachedPlansTest R6-A2/B2 | 3 | 1 | main dispatch 6 Dec 04:10; rerun passed | timing note list; fixed by #5551 |
| UatToolingTest "unit tests of the UAT tooling pass" | 5 and 7 | 2 | schedule 2 Dec 22:43 (7), T-3662 pr (5, rerun failed too) | a subprocess test inside a loaded shard |
| partition crash, no `Result:` line | 6, 7 | 1 + 1 | main, 30 Nov 09:52 (rerun passed) and 1 Dec 17:57 (no rerun) | the leg died, no test named; the postgres log shows `lock timeout` / `canceling statement` |

The four known cases are all found: RecordTriggerBacklogEngineTest E1 (2 legs), TestParallelWatchdogOrphanTest (1 leg),
QueryCursorFieldGrantsTest T6 (1 leg), ScriptRulesFvdTest R5 (1 leg, shard 4).

## 5. Runner facts (all read from the logs)

Every shard leg prints one line at its start, e.g. `test_parallel: runner nproc=4 partitions=4 cpu="AMD EPYC 9V74 80-Core
Processor" memtotal_kb=16367500 loadavg="3.76 1.25 0.45"`.

- CPUs: `nproc=4` in all 54 first-attempt failing legs; `memtotal` about 16 GB. The CPU model is NOT constant: AMD EPYC
  9V74, 7763 and 9V45 and Intel Xeon 6975P-C, 6973P-C and PLATINUM 8573C all appear. The same code therefore runs on
  runners of different single-thread speed.
- Load at the leg start (1-minute average, the start line of the 54 failing first-attempt legs): min 2.17, median 3.26,
  max 4.34, i.e. about one runnable process per core while the four partitions start (that sample includes compile and setup).
- Load at the failure: the logs print it only when a test itself starts the runner script. The watchdog test of run 47599936412
  (attempt 1, shard 7, 6 Dec 03:16 UTC) did: `runner nproc=4 partitions=2 ... loadavg="9.46 8.48 5.90"`: 9.46 runnable
  on 4 cores, about 2.4 per core, for a test that waits 40000 ms for a pipe to close. No other failing leg prints a load
  at the failure.
- One job per shard, 8 jobs in parallel, each on its own runner. Inside a job `TEST_PARALLEL_N=4`: four partitions
  (shard 7 = partitions 25..28 of 32) run in parallel on the same 4 vCPU, each `max_cases: 1`, sharing one Postgres 16
  container. So four test VMs plus the database share 4 cores.
- Wall time of the failing shard-7 legs (`Finished in`, first attempt): extended runs 1315.8, 1538.8, 1762.8, 1786.2, 1786.5 s;
  pull_request and queue legs 80-210 s (they run a selective plan, not the full shard). The two 1786 s legs (1 Dec 17:57 and
  18:27) both ended at the same second count, one with a crashed partition and one with E1, so 1786 s looks like a common limit of a
  partition, not a test duration. The step bound is 60
  min for an extended run, 45 min for a pull_request run.
- Partition count 32 = 8 shards x 4 (`test/shard_manifest.txt` "# partitions: 32"). `scripts/test_parallel.sh` puts files not
  in the manifest into partitions itself ("unlisted file ... -> partition 25"), so the balance drifts from the manifest; the
  sync of the manifest is manual (`scripts/test_shard_plan.sh --append`).

### 5.1 The partition bound of the EXTENDED run, after T-4501 (11-12 Dec 2026)

The "common limit of a partition" the bullet above names is the runner's per-partition wall-clock bound
(`TEST_PARALLEL_PARTITION_TIMEOUT_S`, default 1800 s). Three more extended runs hit it and failed their shard the same way
as the "partition crash, no `Result:` line" row of section 4 -- run 48824549126 (11 Dec 21:56, shard 7/8), run
48865840672 (12 Dec 01:42, shard 4/8) and run 48992374096 (12 Dec 15:35, shards 1/8 and 7/8). All fail with a VM-level
crash, not an assertion: the runner TERMs the partition's
process group, the BEAM shuts down, the `:ex_unit` application's `ExUnit.Server` ETS table goes with it, and the in-flight
test's `on_exit` teardown raises "** (ArgumentError) errors were found at the given arguments: the table identifier does
not refer to an existing ETS table".

Run 48992374096 lost three partitions, and they show both watchdogs of the runner:

| shard | partition | what killed it | the summary line |
|---|---|---|---|
| 1/8 | 1 | the per-FILE stall watchdog: "test file .../platform_processes/rehearsal3_scenario_proof_test.exs has not completed a test for 154s (TEST_PARALLEL_FILE_TIMEOUT_S=120s) -- killing the partition" | "partition 1: 382 tests, 0 properties, 0 failures, exit 1" |
| 1/8 | 3 | the wall-clock bound: "WARNING partition 3 exceeded TEST_PARALLEL_PARTITION_TIMEOUT_S=1800s" | "partition 3: 0 tests, 0 properties, 0 failures, exit 0" (no `Result:` line in its log) |
| 7/8 | 25 | the wall-clock bound: "WARNING partition 25 exceeded TEST_PARALLEL_PARTITION_TIMEOUT_S=1800s" | "partition 25: 919 tests, 0 properties, 0 failures, exit 1" |

The file-stall kill of partition 1 is a READ-STRADDLE, not a slow test: that file declares `file_stall_limit_s: 360`
(T-3319) and its R3 test took 153.3 s, but the runner paired the stale clock of that test with the missing `limit=` of the
NEXT entry, so it killed the partition at "154s" against the 120 s default -- and its own report, read a millisecond
later, already named the next file. The runner reads the marker ONCE per poll now, so the three fields it uses come from
one snapshot.

The killed partitions were still running tests at the bound: three of the four partitions of shard 7 hit it, two of them
killed with 750 and 959 tests already run, and two of the four partitions of shard 4 hit it, killed with 530 and 625 tests
run. The partitions that finished inside the bound took 1407-1782 s -- the extended run puts four partitions on four cores,
so each of them runs slower than it would alone -- so the 1800 s bound sits at the top of what the extended run's workload
needs, and it fires on partitions that are still working. The slowest of the killed ones (partition 13 of run 48865840672)
had run 530 of its ~790 tests when the bound fired, so at that rate it needed ~2700 s for the whole partition. T-4501
therefore raised the extended run's bound to 3000 s (`.github/workflows/ci.yml`, schedule / workflow_dispatch only):
50 min, ~11% more than that measured need. The push, pull_request and merge-queue runs keep the 1800 s default: their plan
is bounded and finishes far inside it. The runner also writes its `killed-<i>.txt` marker for this kill now, so the
summary of such a run names the wall-clock bound instead of printing only "no Result: line (compile/config/crash abort)".

## 6. Options for shard 7

| | Option | Gain | Cost | Risk |
|---|---|---|---|---|
| A | **Lower parallelism in shard 7 only**: `TEST_PARALLEL_N=2` for the leg (or a runner with more cores), keep 8 shards | removes the 4-VMs-on-4-cores contention behind the timing class: the one load sample at a failure is 9.46 on 4 cores (the watchdog test), and Admission, E1 (global log), UatTooling (subprocess) and the crashed partitions are the same kind. Flake share expected to fall; this rests on ONE load sample, so it is a hypothesis | shard 7 wall time roughly doubles (extended run: 1300-1800 s becomes ~2600-3000 s, near the 60 min bound only if the leg grows); `ci.yml` has "matrix.shard is THE ONE KNOB" and the manifest check "header total must equal N*M", and `test_parallel.sh` says "N MUST be identical on every shard", so the knob must become per-leg or every leg changes | the N*M check must be reworked; longer extended runs |
| B | **Smaller shard 7: move files out and use 10 shards**, the heavy, timing-sensitive files (Admission*, RecordTrigger*, UatTooling, TestParallelWatchdogOrphan) into a shard of their own with N=2 | isolates the flaky class, keeps the other shards fast; shard 7 total about -30% | about 1-2 days: the `matrix.shard` list, a manifest re-plan with `scripts/test_shard_plan.sh --append`; branch protection is unaffected (shards are not required contexts) | one more runner (cost, queue); the manifest is hand-kept, so drift returns |
| C | **Retry only a known-flake list**: a list file this option would ADD under `test/` (`flaky_tests.txt`, one line per test: id, date, owner), read by the test runner; a failed test on the list is re-run once, with a hard cap (e.g. 5 entries, an entry expires in 14 days, a failure beyond the cap fails the run) | removes the rerun round (a whole extended run is 20-30 min) without hiding new reds; works for any shard. In this window it would have saved the reruns of 4 of the 7 runs that passed on attempt 2 (those whose test is named); not the 2 shard-6 legs (crash, no test) and not the static-checks job | about 1 day in `scripts/test_parallel.sh` plus a test with the scripted runner; a run with a retry takes +1-3 min | an entry list nobody empties hides real races: the expiry and the cap need a guard test; does not help partition crashes with no test name; would NOT have helped shard 7 in this window (its repeats were real reds or two different tests) |
| D | **Time bounds read from the machine speed**: tests that assert a wall bound (`TestParallelWatchdogOrphanTest`, 40000 ms, run 47599936412; Admission timing) use a `CI_SLOW_FACTOR` from a 1-second calibration at the start of the suite. The runners differ in CPU model (section 5), which is the case for it | fixes the timing class at the cause, not the symptom | 1-2 days, touches each test with a bound | a factor hides real slowdowns if too generous (cap it at 3x); no effect on the "[error]" log-refute class (E1 needed a per-test log capture, now done) or on a load of 2.4 per core that the factor cannot see |

Recommendation (a judgment from the table, not a measurement): shard 7's own record is small (11 first-attempt legs in 7 days, 5 of
them in extended runs, none of them passed on a plain rerun), so do A or B only if a run like 47599936412 (two different
timing tests on two attempts) repeats; start with D for the two or three tests that assert a bound in milliseconds, and C for the single-test flakes of
other shards (it would have saved 4 of the 7 reruns that passed on attempt 2). Add one `loadavg` line at the END of each leg
next to the start line: today there is only the start sample, which is why option A rests on a single failure sample.

## 7. Limits of this record

- Run and test counts are from the logs of the failed jobs of 60 runs; passing legs were not read, so a flake that never
  failed a leg is not here.
- "Rerun" is attempt 2 of the same run, read from the attempts API; a run with three attempts is not in the window.
- The load at the failure exists for ONE leg (the watchdog test); the 54 start-of-leg samples are a different quantity.
- The window starts 29 Nov because the 1000-run list reaches no further back; the extended table of the earlier version of
  this page that listed a 29 Nov 02:19 run is dropped (outside the list).
