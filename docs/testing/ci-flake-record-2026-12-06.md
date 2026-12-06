# CI flake record, 29 Nov - 6 Dec 2026, and options to cut the flakiness of Backend shard 7/8

Input for the owner. Nothing here is built. Read at 2026-12-06 ~06:30 UTC with `gh run list --workflow CI`
(last 1000 runs, from 2026-11-29), `gh run view <id> --json jobs` and the job logs
(`gh api repos/tvolodi-org/letflow/actions/jobs/<id>/logs`). Counts below are from those reads.

## 1. What was read

| Class | Runs in window | Failed |
|---|---|---|
| extended (`workflow_dispatch` + `schedule`) | 22 (12 success, 9 failure, 1 cancelled; the table in 3 also lists the failed 29 Nov run, the 10th) | 9 |
| `pull_request` (branch) | 355 | 14 |
| `merge_group` | 346 | 38 (32 of them are only the `Detect changed paths` job = "main red", see 2) |
| `push` to main | 277 | 1 |

63 failed CI runs; the logs of all 84 failed non-aggregator jobs were read.

## 2. Not flakes, left out of the counts

- 32 `merge_group` failures fail only `Detect changed paths` with `main_red` set. That is the gate refusing a queue
  entry because main itself is red; it says nothing about a test.
- A test that fails the same way in consecutive runs of one branch is a red of that change, not a flake:
  `PostingTest B-CHK-3` (shard 7, T-3627 PR run at 00:29 and 02:27 UTC on 6 Dec), `AdmissionTest T-3465 nine requests`
  (shard 7, three queue runs 30 Nov 18:28-18:54).
- The `gh run view` attempt number is the latest attempt of the run; the first attempt's result is not kept by the
  list view, so "repeated on rerun" below means: failed again in a later run of the same branch or of main.

## 3. Extended runs: failing tests per shard

Extended runs run the FULL shards (the shard job takes 17-30 min); PR and queue runs are selective (3-5 min).

| Run (UTC) | Event | Failing shard: test (one line each) |
|---|---|---|
| 6 Dec 02:46 (attempt 2) | dispatch | 7: RecordTriggerBacklogEngineTest E1 (979/980) |
| 6 Dec 00:49 | dispatch | 7: PostingTest B-CHK-3; 6: PilotRolloutRunbookTest T4, T7; 8: OpeningRouterTest O-READ-1 |
| 5 Dec 14:53 | dispatch | 4: AssetsApproveTasksTest AA-1, AA-3; 5: FreshTenantShippedActiveTest FT-1 |
| 5 Dec 09:03 | schedule | 6: TenantAuditorRoutesTest AC2 |
| 4 Dec 01:59 | schedule | all 6 legs red, 1-3 tests each (UpgradeHttpTest I4, ProductionTenantOnboardingRunbookTest R9, PostingRegistrationTest B-REG-2, FreshTenantShippedActiveTest FT-1, StockApproveTasksTest T1/T5, StockWorkbookImportTest T-WI-1, TenantOnboardingCheckTest SYS-READY, AssetStockIsolationTest I1) - a main-level red (many pins at once), not a flake |
| 2 Dec 22:43 | schedule | 7: UatToolingTest "unit tests of the UAT tooling pass"; 6: EntitiesWriteTypeAccessTest T5 |
| 1 Dec 18:27 | dispatch | 7: RecordTriggerBacklogEngineTest E1; 4: ProductionTenantOnboardingRunbookTest R2; 3: partition crash (no Result line) |
| 1 Dec 17:57 | dispatch | 7: partition 25 "NO Result: LINE (crashed)", 3/4 partitions reported; 6: EntitiesWriteTypeAccessTest T5; 4: ProductionTenantOnboardingRunbookTest R2 |
| 1 Dec 17:24 | schedule | 4: ProductionTenantOnboardingRunbookTest R2 |
| 29 Nov 02:19 | dispatch | 7: AdmissionObservabilityTest stale sweep, GH2718AttachmentInstanceCheckTest R2 A6; 4: Exam NotificationsTest R1 |

Failing shard legs of the 9 failed extended runs plus the 29 Nov run (24 legs): shard 7 = 6, shard 4 = 6, shard 6 = 4,
shard 8 = 2, shard 5 = 2, shard 3 = 2, shard 2 = 1, shard 1 = 1. Shard 7 failed in 6 of the 22 extended runs.

## 4. Per test, flake-like only (failed once or twice, passed in a neighbouring run of the same code)

| Test | Shard | Failures | Reading |
|---|---|---|---|
| RecordTriggerBacklogEngineTest E1 (global "[error]" refute) | 7 | 2 extended (1 Dec 18:27, 6 Dec 02:46) | flake: a fixed fix (#5552) was merged on 6 Dec; the 6 Dec run is before it |
| AdmissionObservabilityTest stale in-flight sweep | 7 | 1 | timing |
| GH2718AttachmentInstanceCheckTest R2 A6 | 7 | 1 | seen together with the line above |
| UatToolingTest (Python UAT tooling inside ExUnit) | 5 and 7 | 2 | a subprocess test inside a loaded shard |
| partition 25 crash, no Result line | 7 | 1 (1 Dec 17:57) | the leg died, no test named |
| ProductionTenantOnboardingRunbookTest R2 | 4 | 3 | repeats on three runs in 1 h: a pin that was red on main, not noise |
| EntitiesWriteTypeAccessTest T5 | 6 | 2 | repeated across two runs |
| FreshTenantShippedActiveTest FT-1 | 5 | 2 | repeated across two runs |

Not found in the failed logs of the window: ScriptRulesFvdTest R5, TestParallelWatchdogOrphanTest and
QueryCursorFieldGrantsTest T6. The task text names them as known cases since 5 Dec; they are not in the logs of any
failed leg that the 1000-run list reaches (those tests appear only as passing lines). The record cannot count them,
so it makes no claim about them; the owner or the next read should check those runs by id.

Per shard over ALL event classes (failing legs): shard 2 = 12 (mostly PR runs: the G01 security matrix pins of
one branch), shard 7 = 12, shard 4 = 8, shard 3 = 6, shard 6 = 5, shard 8 = 4, shard 5 = 3, shard 1 = 1.
Shard 7 in `merge_group`/`pull_request`: 6 legs, all from two branch/queue streaks of one test each (see 2).

## 5. Runner facts (what the logs show; what they do not)

- Public repository, `ubuntu-24.04` standard runner: 4 vCPU, 16 GB (GitHub's published size for public repos).
  The logs do not print `nproc` or the load average, so "loadavg at the failure" is NOT in the data. Adding
  `nproc; cat /proc/loadavg` before and after the shard step would settle it.
- One job per shard, 8 jobs in parallel, each on its own runner. Inside a job `TEST_PARALLEL_N=4`:
  four partitions (shard 7 = partitions 25..28 of 32) run in parallel on the same 4 vCPU, each `max_cases: 1`,
  sharing one Postgres 16 container. So 4 test VMs plus the database share 4 cores.
- Full-shard wall time: shard 7 took 1315-1787 s `Finished in` on extended runs; 8 failing legs ended at
  1785-1788 s in the same way, which looks like a common wall limit of one partition, not a test duration.
  The step bound for extended runs is 60 min, for a PR run 45 min.
- Partition count 32 = 8 shards x 4. Unlisted test files are placed by `test_parallel.sh` into the partitions
  ("unlisted file ... -> partition 25": dozens of files per run), so the balance drifts from the manifest.
  The sync step of `test/shard_manifest.txt` is manual.

## 6. Options for shard 7

| | Option | Gain | Cost | Risk |
|---|---|---|---|---|
| A | **Lower parallelism in shard 7 only**: `TEST_PARALLEL_N=2` for the leg (or a runner with more cores), keep 8 shards | removes the 4-VM-on-4-core contention that the timing flakes (Admission, E1 global log, UatTooling subprocess, the crashed partition) point to; flake share expected to fall, but this is a hypothesis: no load data yet | shard 7 wall time roughly doubles (about +15 to +25 min on an extended run: 1300-1800 s becomes ~2600-3000 s, near the 60 min bound only if the leg grows); 1 line in `ci.yml` + manifest check "header total must equal N*M" means N must be equal on every leg, so all legs change, or the knob must be made per-leg | the global N*M check must be reworked; longer extended runs |
| B | **Smaller shard 7: move files out and use 10 shards**, the heavy, timing-sensitive files (Admission*, RecordTrigger*, Uat tooling) into a shard of their own with N=2 | isolates the flaky class, keeps other shards fast; shard 7 total about -30% | about 1-2 days: `matrix.shard` list is "the one knob", the manifest re-plan with `scripts/test_shard_plan.sh --append`, branch protection is unaffected (shards are not required contexts) | a new shard is one more runner (cost, queue); the manifest is hand-kept, so drift returns |
| C | **Retry only a known-flake list**: a file (`test/flaky_tests.txt`, test id + date + owner) read by the test runner; a failed test on the list is re-run once, with a hard cap (e.g. 5 entries, an entry expires in 14 days, a failure beyond the cap fails the run) | removes the rerun round (a whole extended run is 20-30 min) without hiding new reds; works for any shard, not only 7 | about 1 day in `scripts/test_parallel.sh` + a test with the scripted runner; a run with a retry takes +1-3 min | an entry list nobody empties hides real races: needs the expiry and the count limit to be enforced by a guard test; does not help partition crashes with no test name |
| D | **Time bounds read from the machine speed**: tests that assert a wall bound (`TestParallelWatchdogOrphanTest` 40000 ms, Admission timing) use a `CI_SLOW_FACTOR` from a 1-second calibration at the start of the suite | fixes the timing class at the cause, not the symptom | 1-2 days, touches each test with a bound; the risk is mostly review effort | a factor hides real slowdowns if it is too generous (cap it at 3x); no effect on the "[error]" log refute class (that needs a per-test log capture) |

Recommendation (a judgment from the table, not a measurement): do C now (cheapest, bounded, reversible), put
`nproc; cat /proc/loadavg` into the shard step the same day, and decide A against B after one week of load data.
D applies to the two or three tests whose bound is a number of milliseconds.

## 7. Limits of this record

- Run-level and test-level counts are from the logs of the failed jobs only; passing legs were not read.
- "Repeated on rerun" cannot be read for first attempts (see 2); the list view keeps the last attempt.
- No loadavg or CPU number is in the logs; the 4 vCPU figure is the size GitHub publishes, not a value read in the runs.
- The window starts 29 Nov because the 1000-run list reaches no further back.
