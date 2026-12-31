# Merge queue on tvolodi-org/letflow

The repository moved to `tvolodi-org/letflow` on 2026-10-14 (T-0165). The old
`tvolodi/letflow` name redirects.

`main` is governed by the ruleset `main-queue` with a merge queue:

- merge method: squash;
- no bypass actors: direct pushes to `main` are refused for everyone;
- required checks: `Backend gate (mix letflow.check)` and `Frontend gate (npm run check)`.

## How to land a change

1. Open a pull request against `main` and wait for the required checks to pass.
2. Enqueue it: use "Merge when ready" in the pull request UI, or the GraphQL
   mutation `enqueuePullRequest`.
3. GitHub runs the same checks on a temporary `gh-readonly-queue/main/...` branch
   and squash-merges the pull request when they pass.

## Reuse of a green pull-request run (T-4665)

A `merge_group` run skips its heavy legs (backend static + shards, and the frontend, mobile,
UAT-tooling and stock e2e legs that passed in the pull request's own run) only when the git
tree of the merge-group commit equals the tree of the pull request head, the group base is
an ancestor of that head, `ci-main-red` is not set, and the latest `pull_request` run for
that head is green on its first attempt and younger than 24 h. In every other case, and on
any API error, the full run goes. The rules are in `scripts/ci_merge_group_reuse.py`.

Every merge-group run says which way it went in the summary of job "Merge-group reuse
decision": `merge_group reuse: tree <hash> green run <id>` or `merge_group reuse: none
(<reason>)` (stock e2e prints the same line in the log of its "Decide" step). The push run
on `main` and the nightly Extended CI are unchanged.

## Emergency

If the queue itself is broken, a repository admin can disable the ruleset
temporarily. See the infrastructure runbook for the procedure.

## Bounded standard CI (T-2155)

`pull_request`, `merge_group` and push to `main` always use an explicit bounded backend
test plan. Only the nightly schedule (01:17 UTC) and `workflow_dispatch` run the full
suite, including exam and slow tests. Required check names stay
`Backend gate (mix letflow.check)` and `Frontend gate (npm run check)`.

- A pull request also runs the whole unit tier (every test file with an `:unit` tag: the tests that
  need no database), split among the 8 `backend_shard` jobs on top of the bounded selection, each file
  once (`scripts/ci_select_tests.py::add_whole_files`, T-5420). The file budget below does not apply to
  it. Merge-group and push runs do not add it.
- `scripts/ci_select_tests.py` maps changed files to conventional tests, the two-hop
  module-reference graph, source scanners and tests mentioning config-selected modules.
  Module changes also nominate that module's own tests. Identity/permission changes
  nominate identity, API and scope-enforcement tests; ledger/event-store/migration
  changes nominate ledger, event-store and migration tests. Config changes nominate
  configured modules plus identity, engine and ledger coverage.
- Admission priority is fixed global pins, directly changed tests and conventional
  pairs, high-risk tests, the changed module's tests, then at most three related test
  families. The plan holds at most 160 optional files and 120 seconds of manifest weight
  per partition (32 partitions, four per shard), plus the reserved checks, which are
  never omitted (see below). Unknown files cost 15 seconds. Overflow
  is listed in `ci_deferred.txt`, never silently changed to a full suite. These are
  estimates; runtime deadlines remain authoritative.
- A tenant-migration change (a file under `priv/repo/migrations/` or
  `lib/letflow/tenant_provisioning.ex`) also reserves the whole migration impact list:
  the manifest-position pins, the tenant table oracle comparisons and the manifest
  replay cases (`test/fixtures/security_probes/g09_migration_impact_tests.txt`, the
  list the G-09 probe re-derives from the tree). A file of that list that does not fit
  the budget fails selection rather than disappearing from the gate.
- Every standard run, including web/mobile/docs-only changes, reserves the permission
  golden, route inventories, install boundaries, previous-pack compatibility, ledger
  registrations and two identity writer inventories (`binding_writers_scan_test` and
  `tenant_update_changeset_removed_test`). Backend path filtering cannot skip them.
  Static checks, boundary checks
  and the production permission golden check still run in `backend_static`. A fixed
  pin that cannot fit fails selection rather than disappearing from the gate.
- The whole-tree source scans (the "real tree" scans: a test that reads a whole tree of
  the backend source and pins it with an allowlist, a ledger or a count) are reserved for
  every diff that touches the backend source (`lib/`, `priv/`, `config/`, `scripts/`,
  `test/support/`). Every such reader is a member of the class, including a file that
  also holds database-backed cases: the scan itself is a pure function of the tree, and
  leaving such a file out left a real whole-tree scan
  (`write_handler_registration_surface_test.exs`) deferrable, so a forbidden handler
  caller could merge unseen. A reader counts whether it reads the tree directly (a recursive glob
  over a backend-source root or subtree, also when the `**` is a token of its own in a
  path chain such as `["lib", "**", "*.ex"]` or `Path.join([root, dir, "**", "*.ex"])`
  with `@roots ["lib", "priv"]`) or through a helper: the scan of the role-scope-grants
  writers calls `Scan.scan(["lib", "priv/modules"])`, so its wildcard lives in the called
  scanner and not in the test source, and a literal-only discovery left that scan
  outside the class and its pin unverified. A fixed-depth reader
  (`lib/letflow/ledger*.ex`, `priv/modules/*/pack.json`) is not recursive and is not a
  member. A scan of the handoff tree is not a member: it is outside the backend source
  (the test tree counts, because it contains `test/support/`). The stamp opener scan is reserved as
  well whenever the diff adds or changes a `Repo.query` / `SQL.query` /
  `Ecto.Adapters.SQL.query` call, or touches a file of that scan's `@dynamic_sql_files`
  list (the list is read from the scan itself, never from a hand list). A scan that is
  only a candidate is deferred to the nightly run when the budget is exceeded, and a
  deferred scan is a scan that does not run: main went red on `0d2bbf8b5` because the
  stamp opener scan ran only in the extended run, so ~21 non-literal SQL sites merged
  unseen (T-2689). The class is derived from the tree, so a whole-tree scan that lands
  later is covered on the day it lands.
- A reserved check is never omitted. The 120 seconds per partition budget the optional
  candidates; a reserved check that does not fit its partition's budget is admitted
  anyway, and only the whole run's budget (32 partitions) is a hard bound. A reserved
  set that does not fit the whole run fails selection rather than disappearing from the
  gate.
- A change of the stock pack or module (`priv/modules/stock/`,
  `lib/letflow/modules/stock/`), of the upgrade / accepted-manifest-hash code or of the
  upgrade proof's fixtures reserves the stock pack bump proof
  (`test/letflow/modules/stock/pack_bump_upgrade_test.exs`, T-3287).
- Route/router, plug, authorization, permission and scope source changes also reserve
  the tenant-admin/platform inventories, scope route walks and their route-class
  siblings. Route snapshot changes and module permission/policy declarations use the
  same file map in `scripts/ci_select_tests.py`. The flag-authority scan (including
  AC 24) is reserved for every change to its inputs: Elixir sources under `lib/`,
  `priv/` (including seeds and solution packs), `config/`, `scripts/`, `.github/`,
  `deploy/`, `rel/` and `mix.exs`. These checks precede optional related tests and
  stay within the existing 160-file and per-partition time budgets; they cannot be
  deferred to the nightly run.
- Former full fallbacks (large diffs, sensitive paths, missing diff/manifest, deleted
  sources, config atoms, selection errors) use bounded safety coverage. `CI_SELECTIVE=off`
  now requests that safety coverage, not a full standard run. A selector process failure
  or malformed output fails the gate; standard shards refuse to start without a plan.
  Docs tests use the same planner and budget, with no separate long-running bypass.
  The legacy `selective-probe/` PR prefix still ignores `CI_SELECTIVE=off`; both
  ordinary and probe PRs remain bounded.
- Rollout order: bounded selection ships with the previous job limits (changes 10,
  static 30, shards 45, aggregator 15, uat tooling 10, marker 10, frontend 30, mobile 45 minutes).
  Measure successful hosted stock-only, config-only and identity-only standard runs,
  recording execution and queue times separately. Only after all three finish within
  ten minutes, set repository variable `CI_TIMEOUT_MINUTES=10`. This activates
  `timeout-minutes: 10` for **every** standard job. Unsetting the variable restores
  the rollout defaults in one step; it never enables full standard selection.
  Schedule/dispatch explicitly use 60 minutes, independently of the variable.
- The four long jobs (static, shard, frontend, mobile) record a deadline in their first step.
  Their long commands (mix, npm, flutter) run through `scripts/ci_job_deadline.py -- <command>`,
  which stops the command 45 seconds before the job limit,
  prints the job and unfinished shard files (running or pending without a partition
  `Result:`), and fails with exit 124. The reserve allows diagnostics and cleanup;
  Dependency-download steps (`mix deps.get`, `npm ci`, `flutter pub get`, the Gradle-backed
  `flutter build apk/web`) pass `--retry-downloads`: one retry after a 15 s pause, only when the
  output matches a download/network pattern (`DOWNLOAD_FLAKE_PATTERNS`), logged as `retry 1/1: <pattern>`
  and added to the step summary; a compile or test failure is never retried, and the pause and
  second run count against the same job deadline (T-2224).
  GitHub's job timeout is the backstop, including for hung actions. Actions cancelled
  before a wrapped command cannot emit the watchdog's diagnostic. A timeout stays red:
  no retry or rerun-to-pass; shorten/split the selected tests or move overflow to nightly.
  A failed/cancelled shard makes the required backend aggregator fail. A merge-group
  failure ejects that entry and cannot write the main-only marker, so other queue
  entries are not held by its timeout. Queue wait is measured separately from job
  execution; a per-job cap does not cap total workflow wall time across dependencies.
- Successful standard push plans are retained for 14 days as
  `standard-backend-selection`. Each nightly shard compares its actual ExUnit failure
  headings with the successful standard push plan at the **same SHA**. An omitted
  failing file is reported as `selector miss` with its test name in the nightly
  summary, with the compared push's base..head commit range from `ci_range.txt`.
  Missing/expired evidence is reported as coverage unavailable, not zero
  misses. Crashes and timeouts are not classified as missed tests. The operator counts
  these findings as `selector miss` in the defect ledger and creates a p1 task traced
  to the responsible change after a lighter day; fixes return through standard CI.
- A failing backend run on main sets `ci-main-red`, unless it is a flake (T-4739): a red full run
  (schedule/dispatch) whose sha has a green schedule/dispatch run sets no tag and logs a `flake:` line;
  a bounded push is no proof and a failed lookup keeps the tag. The merge queue stops with
  "main full CI red" until a `fix(...)` or `[main-fix]` entry lands. Repair entries also
  use bounded high-risk coverage. Successful schedule/dispatch verification
  (backend, frontend and mobile) of a descendant clears the marker, and so does the green
  Extended proof dispatched on the branch of a fix PR once the fix is on main (T-4731; a red
  proof sets the marker again on the fix's merge commit); a green bounded push alone does not. A nightly failure and fix never force a full standard run.

Accepted risk: bounded coverage can miss a cross-module regression until extended CI.
No demo or production promotion is allowed while the last nightly is red. At
promotion/phase gates run `workflow_dispatch` to verify the fix with extended coverage.

**The exact set (T-5423).** `test/exact_set.txt` lists the test files that protect money, the
ledger, access and tenant separation. Every bounded run that changes a backend-relevant path
(`BACKEND_PATHS_RE`) outside `web/` and `docs/` runs all of them on top of the selection (`scripts/ci_select_tests.py --exact-set`), and
the plan's reason names the file. The check knows these kinds only by the directories and name words
of `EXACT_SET_KIND_RE`: a file it finds that is not in the set is listed, with a reason, in
`test/exact_set_left_out.txt` (the whole of them does not fit the 10-minute limit; only a file that needs a
database or a live service is left out for its time), and a new one that is
in neither file fails `test/letflow/ci_select_tests_test.exs`. A test of these kinds with another
directory and name is added by hand. A file is of these kinds when access or tenant separation is its
subject; a feature test that merely includes a 403 or cross-tenant case is left to the selection. A listed file that no longer exists fails the selection:
delete or rename its line in the same change. A plan that holds the set is placed on the partitions
by the measured times of `test/plan_weights.txt`, heaviest first; this changes the placement only,
never which tests run. When the slowest shard drifts towards the limit, refresh that file from the
shard job logs.
