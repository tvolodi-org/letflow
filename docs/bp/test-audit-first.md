# Test audit (C): what to do first

Task T-4102, owner D-259 (5 Dec 2026). **Docs only: no test was changed, removed or run.** This page ranks the
proposals of the four audit pages by minutes saved per day divided by risk. Nothing here is new measurement: every
number is copied or computed from [test-audit-lab.md](test-audit-lab.md), [test-audit-mix.md](test-audit-mix.md),
[test-audit-web.md](test-audit-web.md) and [test-audit-uat.md](test-audit-uat.md) (read at origin/main of 5 Dec 2026).
A number I could not verify is marked UNVERIFIED; a rank that rests on one is a guess and says so.

**Risk scale (what a merge could stop protecting).** 1 = no assertion is lost (the same test still runs, or only a wait
bound or a duplicate copy goes). 2 = the assertion stays but a leak between tests, a hidden case or a weaker proof is
possible, or the estimate has not been checked against the bodies. 3 = two layers guard different things and one would
be left alone (no row below has 3: the audits found those clusters and said "do not touch", see the end).
**Rank = minutes saved per day / risk.** A higher rank is done first.

**Runs per day.** Lab suite: 1,104 `tests` runs in 60 days = 18.4 per day (lab page, section 4; includes reruns). Mix
nightly: 1 per day. Web vitest: at most 58 per day (3,470 `checks` runs in 60 days; the share that runs web is UNVERIFIED,
so web rows are an upper bound). UAT smoke: UNVERIFIED (603 run files, no date span read); I assume 20 per day, so
that row moves in proportion. Wall minutes: lab = work / 2 shards; web = CPU / 3 workers (`lf.sh`).

## What to do first (top rows, ranked)

| Rank | Suite | Change | Min saved per run | Runs / day | Min saved / day | Risk | What a merge could stop protecting | Measured before / after by |
|---:|---|---|---:|---:|---:|---:|---|---|
| 1 | UAT smoke | Find why the runner cleanup takes 55-86 % of BP-DESIGNER-34, PLATFORM-24, PLATFORM-25, then shorten it (cause not read) | up to 5.5 (330 s) UNVERIFIED | 20 UNVERIFIED | up to 110 UNVERIFIED | 1 | nothing in the scenario content; a cleanup that leaves residue | `ms` per phase in `state/uat-runs/*/run.jsonl`, median of the same three processes |
| 2 | Lab | Run the 75 inherited tests of `PromiseAnchorTests(RetroMetricsTests)` once (mixin instead of subclass) | 2.7 wall (325.6 s work), measured | 18.4 | 50 | 1 | nothing: same assertions stay in `RetroMetricsTests`; check the 4 own tests still run | `state/lab-tests-durations.json`: sum of `tests`, `shards[*].run` |
| 3 | Lab | Build the product and its clone once per class in `Base.setUp`, copy per test | 5-7 wall, take 5 (580-870 s work) UNVERIFIED | 18.4 | 92 UNVERIFIED | 2 | state leaking between tests that mutate the clone (keep a copy per test) | same durations file; first time `setUp` with a timer in one file |
| 4 | Lab | Parametrise the ~25 promise-theme tests (cluster C) | 1.9 wall (225 s work) UNVERIFIED | 18.4 | 35 UNVERIFIED | 2 | a case hidden in the table; assertions equality not read | same durations file; each row keeps its own name |
| 5 | Lab | `UatSmokeTests` (175 tests): one product tree per class | 1.5 wall (175 s work) UNVERIFIED | 18.4 | 27 UNVERIFIED | 2 | leak between smoke tests. Overlaps row 3 (not additive) | same durations file, class `UatSmokeTests` |
| 6 | Lab | Inject a short bound into the waiting tests (the three ~30 s ones, two `ScriptTests` of 13 s, two lab-suite 15 s); keep one real-time instance in the extended set | 1.2 wall (120-150 s work) UNVERIFIED | 18.4 | 22 UNVERIFIED | 2 | the real bound is no longer proven in the standard run | same durations file, the 7 named tests |
| 7 | Lab | Store-only base class for read-only classes (`ExceptionsTests`, 178 tests) | 0.6 wall (up to 70 s work) UNVERIFIED | 18.4 | 11 | 1 | nothing: a test that needed git fails loudly | same durations file, class `ExceptionsTests` |
| 8 | Web | Group the small files of the stock, assets and codes families (kits exist) | 0.28 wall (50 s CPU) UNVERIFIED | 58 max | 16 max | 2 | a shared `vi.mock` block hides a per-file mock difference | vitest `Duration` and the environment/import percentages, median of 5 runs, `agg.py` of T-4100 |
| 9 | Mix nightly | `test_shard_plan.sh --append` (332 unlisted files) and refresh the weights | about 5 (slowest partition 1787 s toward the mean ~1470 s) UNVERIFIED | 1 | 5 UNVERIFIED | 1 | nothing: the manifest is balance only | nightly "Finished in" per partition and job time of the same 8 shards |
| 10 | Web | Move the 1000-row cap and paging tests to hook level (3 files), keep one page case | 0.17 wall (30 s CPU) | 58 max | 10 max | 2 | the page wiring of the cap if the one page case is dropped | vitest per-file ms of `CodesPage.labels`, `CodesPaging`, `AssetCardsPaging` |
| 11 | Web | `documentsErrors`: one render per language, not per reason | 0.05 wall (10 s CPU) | 58 max | 3 max | 1 | the render of one reason per language stays | vitest ms of that file (14.8 s now) |
| 12 | Lab | Cluster B: same test name in several classes | 0.15 wall (17.7 s work), measured | 18.4 | 2.8 | 1 | nothing, same cause as row 2 | same durations file |
| 13 | Mix nightly | Move the shared two-tenant setup of `CardImportTest`, `InstanceBindingTest` and 3 more files to `setup_all` (C1, C2) | about 4 after row 9 (450 s of one partition, not the slowest) UNVERIFIED | 1 | about 4 UNVERIFIED, rank formula gives 2 | 2 | leakage between tests; "nothing written" assertions need their own baseline | nightly "Finished in" of partitions 6 to 8 |
| 14 | Mix | Build the 999 rows of `test/letflow/modules/stock/form_count_router_test.exs` by one insert | 0.6 (35 s) UNVERIFIED | 1 | 0.6 | 1 | the row cap stays asserted | log line of that test (42.7 s now) |

Rank values (min saved per day / risk): 1 = 110; 2 = 50; 3 = 46; 4 = 17.5; 5 = 13.8; 6 = 11; 7 = 11; 8 = 8; 9 = 5; 10 = 5;
11 = 3; 12 = 2.8; 13 = 2; 14 = 0.6. Rows 1, 3, 4, 5, 6 and 8-11 rest on an estimate or an assumed run count; only
rows 2 and 12 are measured. Row 1 is first because of its size even at a third of the estimate (rank 37).

**Not ranked, no number (all UNVERIFIED or zero minutes):** wire or retire the ~105 browser specs that no workflow runs (0 CI
minutes, 493 tests of maintenance, risk 2); group the 7 `iss-*` and 8 `list-detail-*` specs (no timing); table-drive
SEC-STOCK-05 and SEC-PLATFORM-01 (25-40 % of 111 steps, risk 2, no seconds); a shared exam fixture for BP-EXAM-09..14
(about 7 steps each, risk 2); move the subprocess-heavy mix tests (`ci_select_tests`, `fleet`, `demo_upgrade_check`,
`demo_showroom_seed`: up to 1,000 s of partition time) to the extended-only set of T-4065 (risk 2, saving per standard run
unknown); jsdom to `node` for files without DOM (web, share of the 29 % environment time unknown); one real flutter run
for durations (none logged); a `coverage` run of web (`test:coverage` exists, was not run).

**Do not touch (the audits found they guard something no other layer guards, risk 3):** SEC-OLD-05 retry by client id (no Mix test
for the rule); the UAT permission and posting-task routing steps (enforcement and the task hop are only proven through the
deployed edge); the flaky slot/launcher tests (105 logs, 39 tasks): stabilise first, never move them to the extended set.

## Order of the first three tasks to queue

1. **Lab: run the inherited tests once (row 2) and add a `setUp` timer to one file.** Smallest change, measured saving
   (about 2.7 min per run, 163 s per shard), and the timer turns row 3's UNVERIFIED into a number.
2. **UAT: read the runner cleanup of BP-DESIGNER-34 and one `run.jsonl` (row 1), then shorten it.** A read-and-measure
   task first; the largest figure of the whole audit, but its cause and its run count are not verified.
3. **Lab: shared product and clone in `Base.setUp` (rows 3 and 5)**, after task 1 has given the real setUp share.
   (Mix row 9, the manifest `--append`, is independent and cheap and can go in parallel as a fourth.)

## What the owner must decide

- How many UAT smokes run per day (row 1 is 110 min/day at 20, 55 at 10): which data is the authority.
- Whether tests that wait out a real bound may use a short injected bound in the standard run, with one real-time
  instance kept in the extended set (row 6).
- Whether a table-driven or grouped test may replace many named tests (rows 4, 8): each row must keep its own name.
- Whether the ~105 browser specs outside CI are run nightly or retired (zero minutes, a decision on maintenance).
- Whether the flaky slot tests are stabilised before any move to the extended-only set (T-4065).

## What this page does NOT show

- Any new measurement: it ranks the four pages, so it inherits their limits (nothing was run; setUp versus body is not split in the lab durations; mix timings come from one night of one shard of eight; web numbers from 8 logs of the team's check step, not product CI; browser and flutter durations absent).
- The runs per day of the smoke (assumed) and the share of checks runs that run web (upper bound used).
- Additivity: rows 3 and 5, and rows 9 and 13, overlap; summing minutes per day over the table overstates the gain.
- Coverage or mutation evidence: no tool is wired in the lab, mix, UAT or browser layers; web `test:coverage` was not run. "Risk" is a reading judgement on the 1-2 scale above, not a measurement.
- CI minutes versus engine minutes: the lab suite and web vitest run on the team host; mix nightly and standard CI run on GitHub, so minutes of different rows cost different things.
- Any effect of a change: nothing was changed.
