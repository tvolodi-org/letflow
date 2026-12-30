# Runbook: CI path filter and merge queue

What to do when `main` is red, when the merge queue ejects a group, or when a PR cannot be
merged. Companion to `docs/merge-queue.md` (the queue's setup and the selective-test scheme).
Cites symbols and step names, not line numbers.

## 1. Which gates run: `scripts/ci_changed_paths.sh`

Job `changes` in `.github/workflows/ci.yml` (step "Compute changed paths") pipes the changed-file
list into `scripts/ci_changed_paths.sh`. It prints three lines: `backend=`, `frontend=`, `mobile=`
(`true|false`). Each is one regex over the list:

| Gate | Regex | Runs when a change touches |
|---|---|---|
| backend | `BACKEND_PATHS_RE` | `lib/`, `priv/`, `test/`, `config/`, `mix.*`, `scripts/*.sh`, `scripts/uat/` (the UAT runner tooling; the backend gate runs its own suite through `test/scripts/uat_tooling_test.exs`), `deploy/`, `.github/workflows/`, `docs/requirements.yaml`, `docs/roles.md`, `docs/runbooks/` and the other docs the suite reads by name |
| frontend | `FRONTEND_PATHS_RE` | `web/`, `priv/labels/`, `priv/permission_matrix/`, `ci.yml`, the script itself, the two **kinds files** and the other web-test inputs outside `web/` (below) |
| mobile | `MOBILE_PATHS_RE` | `apps/mobile/`, `web/src/styles/tokens.css` (the phone's colours are generated from it, so a change of the web's tokens runs the mobile gate), `ci.yml`, the script itself |

**The kinds-files rule (T-1509).** `lib/letflow/modules/assets/documents/kinds.ex` and
`lib/letflow/modules/stock/documents/kinds.ex` (their `header_keys`) are mirrored by the web
`DOC_KINDS` (test `documentsModel M1`). A backend-only change to them used to skip the frontend
gate and turn `main` red twice (#4024, T-1508). Both files are now in `FRONTEND_PATHS_RE`, so such
a change runs the frontend gate. Add another mirrored backend file the same way: put it in the
frontend regex, keep the rule one single-quoted line.

**Other inputs of web unit tests (T-4641).** The same holds for a web unit test that compares a web
registry or a list with files outside `web/`: `priv/print_forms/*.json` and
`lib/letflow/documents/form_template.ex` (`officialFormsModel` M1, M3), `priv/modules/*/pack.json` and
`docs/design/process-designer.md` (`processDesignerNote` D2). A change to one of them runs the
frontend gate, so a new print form without its web registry entry, or a new pack attribute key
without its row in the note, is red in its own PR and not on `main`.

Rules to remember:

- Anything the backend gate reads **by name** must match `BACKEND_PATHS_RE`, or a change confined
  to that path merges without the gate. The guard test `test/letflow/ci_backend_path_filter_test.exs`
  checks this; a new fixture or doc the suite reads counts too.
- Editing the script or `ci.yml` runs every gate.
- Fail-safe: if the diff, the script, or its output fails, the step exits non-zero and CI runs
  every gate. A push to `main` never says `false` for backend; for frontend and mobile it uses
  the push range (`before..sha`, T-1614); the nightly and `workflow_dispatch` never say `false`.
- Docs-only changes: `scripts/ci_docs_only.sh` nominates docs tests for the bounded planner.
  Every standard change also runs fixed identity/global pins and static checks; backend
  filtering cannot skip those, including on web/mobile-only PRs.
- The required checks (`Backend gate (mix letflow.check)`, `Frontend gate (npm run check)`) are
  always reported; a gate that is not needed reports success without work.

## 2. Main is red

A failing job of a run on `main` (push, nightly, dispatch) writes the tag **`ci-main-red`** on that
commit as soon as it ends (T-4917): the jobs `backend`, `frontend` and `mobile` end with a step
`if: failure()` that calls `scripts/ci_mark_main_red.sh`, so the tag is there within 1-2 minutes of
the first red job and the merge queue fails fast from then on, not when the last job of the run ends.
The script is idempotent and never moves the tag back to an older sha; job `full_run_marker` calls
the same script at the end of the run and remains the only place that CLEARS the tag (rule 4
below). Pull-request and merge-group runs never write it. Exception (T-4739, flake): when a red FULL run (schedule or
workflow_dispatch) has a GREEN schedule/workflow_dispatch run of the SAME sha, the marker sets no tag, writes
`flake: sha <sha> red in run <id>, green in run <id> (failed: <jobs>)` to the step summary and to the
`full-run-flake-log` artifact. A bounded push never counts as that green run, and a failed lookup keeps
the tag (fail closed). While the tag exists, step "Main red guard (merge queue)"
fails every merge-group run fast with "main full CI red (since <sha>)". Pull-request runs are not
blocked, so authors can keep working; only landing stops.

Steps:

1. Read the failure: `gh run list --branch main --workflow CI --limit 5`, then the failing job's
   log (`gh run view <id> --log-failed`; add `--allow-escape-sequences` if the API refuses ANSI).
   `git rev-parse refs/tags/ci-main-red` (after `git fetch --tags`) is the first red commit.
2. Classify it: your change broke it (fix forward), a path-filter gap (section 1), or a flaky test
   (section 4). Do not just re-run.
3. Land the fix through the queue with the **`[main-fix]` title rule**: the queue entry's commit
   subject must start with `fix` followed by `(`, `:` or `!` (for example `fix(GH #N): ...`), or
   contain `[main-fix]` anywhere (case-insensitive). The guard then sets `force_full`: that group
   uses the **bounded high-risk** backend plan and is allowed to land. A subject like
   `Fix the ...` without the bracket form does not match (`fix` must be followed by `(`, `:`, `!`
   or end of line); add `[main-fix]` when unsure.
4. After the fix merges, run extended verification (`workflow_dispatch`, or the next
   nightly). `full_run_marker` deletes `ci-main-red` when backend, frontend and mobile all
   succeed on a descendant, or (T-4731) when the green Extended proof dispatched on the fix
   PR's branch belongs to a fix that is already on main (the push path reconciles the
   `extended-proof` status on every push to main; a proof that turns red after the merge sets
   the tag again on the fix's merge commit). A green bounded push alone cannot prove recovery. No demo or production promotion while the last nightly is red.
   The operator logs nightly omissions as `selector miss` with test and commit range in
   the defect ledger, and creates a p1 task traced to the responsible change after a lighter day.
5. Operator escape (only if the tag is stale, for example the red commit was reverted and the run
   was cancelled): `git push origin :refs/tags/ci-main-red`. Say why in the PR or report.

T-4731, Extended proof on the PR: while `ci-main-red` exists, job `fix_proof` dispatches the Extended run
(`workflow_dispatch`, input `proof_for_pr`) ON THE PR BRANCH for a `fix(` / `[main-fix]` pull request of this
repository from an engine branch (`team/T-<n>`; never a fork, never another branch), once per head sha. Job
`proof_status` writes the commit status `extended-proof` (success / failure; the run id is the link) with the
workflow's own token. A fix group may queue while the status is pending; failure or no proof blocks it. The tag
clears when a green proof's head (or, for a squash merge, the PR's merge commit) is an ancestor of main and the
red sha is an ancestor of the proof head; a proof that turns red after the merge sets the tag again on the fix's
merge commit. An unmerged PR proof never clears the tag. Rules and tests: `scripts/ci_fix_proof.py`,
`test/letflow/ci_fix_proof_test.exs`. `check_pr_gates.sh --main-red` requires the body line
`Extended proof: run <id> <conclusion>` on such a PR.

Do not queue unrelated work as `[main-fix]` to jump the guard. Fix groups use bounded coverage;
full verification belongs to extended CI.

## 3. The queue ejects a group, or a PR is unmergeable

The queue builds a temporary branch `gh-readonly-queue/main/pr-<n>-<sha>` (the PR merged on top of
the groups ahead of it) and runs the required checks on it. A red group is ejected and the PRs
behind it are rebuilt without it.

Reading a failed merge-group run:

1. Find it: `gh run list --event merge_group --limit 10`, or the PR's checks link. The run's head
   branch is the `gh-readonly-queue/...` name.
2. Job `changes` first. Its step summary says the mode (`Backend tests: selective|full`), the
   docs-only decision, and whether the Main red guard fired. A "main full CI red" error means you
   are blocked by section 2, not by your change.
3. Then the red leg: `backend_static`, one of the 8 `backend_shard` jobs, or the frontend gate.
   List the failures: grep the shard log for `^  [0-9]+) test` and `Result:`. CI logs of the
   gate job do not name the failing test by themselves.
4. Compare with the PR run. Passes on the PR but fails in the group means one of: a combination
   with a PR ahead of you (two modules break each other, the "accepted risk" in
   `docs/merge-queue.md`), a path-filter gap (the PR run skipped a gate the group ran), a
   time-of-day or load-dependent test (section 4), or a pin that a sibling change moved
   (counts, migration version, permission golden). Merge `origin/main`, re-take the pins, push.
5. A shard cancelled at its time limit with no failed test is not a content fault; re-run it once.
6. A Hex timeout in `mix deps.get` is infrastructure; re-run.
7. A gate job whose log says a leg's result is `abandoned` (for example `changes (Detect changed
   paths) result is 'abandoned'`) lost its runner; no test ran in that leg. It is infrastructure:
   re-run the failed jobs, or push a new commit (T-1513, 2026-11-09).

Unmergeable PR checklist: merge conflict (merge `origin/main`; for registries keep both sides'
entries), PR body fails `scripts/check_pr_gates.sh` (the `## Gates` block), a required check missing
(a path rule skipped it wrongly, or a job was renamed: the job `name:` strings are required-check
contexts, see decision 0018), or the ruleset `main-queue` itself is broken (admin only, see
`docs/merge-queue.md` "Emergency"). Re-enqueue after fixing; do not bypass the queue.

## 4. Flaky tests

A test is flaky only after you have read the failure and tied it to untouched code. One failure of
several is often yours. An ejected group is not proof of a flake.

Two worked examples from 2026-11-08:

- **Time-of-day (T-1505, #4046):** `test/letflow/ledger/as_of_date_test.exs` failed for every PR
  between **15:00Z and 23:00Z**. The cause was a date taken in Tokyo (+09:00) used against a
  tenant defaulting to Asia/Almaty (+05:00); from 15:00Z to 19:00Z the Tokyo date is ahead, so the
  product correctly answered `as_of_date_in_future`. Failures reported after 19:00Z were not
  traced separately; the reported 15:00Z-23:00Z span is the observed one. Fixed by computing each date in the zone
  under test. The wait for the window to pass is gone. Lesson: a failure that appears at the
  same hour every day is the clock; do not wait it out, and note that a repro attempt outside the
  window passes (the first attempt at 19:04Z did).
- **Timing (T-1507, #4048):** `CompleteTaskFormHookCrashTest` (F4-08a/b/c, backend shard 7/8)
  ejected merge-group runs. The spin script had a 50 ms timeout while a separate process polled
  for the worker and killed it; on a loaded runner the killer lost the race. Fixed by a longer
  killer deadline and an explicit `timeout_ms`. It could not be reproduced on a quiet host, so
  the fix is by reading the code; say so in the PR instead of claiming a red proof.

- **Docs-tests hang (historical T-1325/T-1513):** the former retry and 38–45 minute
  docs runner was removed by T-2155. Docs tests now use the same bounded plan as
  other standard changes. Inspect the plan/deferred artifact and the job timeout;
  never restore the full docs set or lengthen the standard deadline.

Handling:

1. Quote the failing test name and the sibling tests' durations from the same log. Do not name
   "load" as the cause without them, and do not raise a timeout as the fix without evidence of
   load rather than a hang.
2. Prefer making the test deterministic (inject the clock, wait on a condition with a bounded
   poll, no sleeps) over retries. Never skip or delete the test.
3. A repeat of the same failure is a defect, not noise: fix it before the next unrelated merge.
4. If the flake keeps `main` red, follow section 2 and land the fix with `[main-fix]`.
5. Cluster-wide guards on the team's shared Postgres (`pg_stat_activity` reaper tests,
   `admin_shutdown`) can fail from sibling tasks; that is not CI's flake, say so in findings.

## 5. Runner images are pinned

Every job in `.github/workflows/` runs on `ubuntu-24.04`, not `ubuntu-latest` (T-1566).

Why: GitHub moved `ubuntu-latest` to `ubuntu-26.04`. Playwright has no Chromium build for it
(`Playwright does not support chromium on ubuntu26.04-x64`), so `Stock browser e2e (playwright)` failed
in merge groups and each failure ejected the whole group, although CI had passed.

When changing the image, move all workflows together and run the stock e2e job on the new image first.

## 6. Quick reference

| Symptom | Look at | Do |
|---|---|---|
| Merge-group run fails in 1 minute with "main full CI red" | tag `ci-main-red`, section 2 | land a `[main-fix]` / `fix(...)` entry |
| Frontend gate skipped, `main` red on a web test | `FRONTEND_PATHS_RE` | add the mirrored backend file to the regex |
| Group red, PR was green | shard log, `Result:` lines | section 3 step 4 |
| Fails only at certain hours | test uses wall clock / zones | section 4, T-1505 |
| Shard timed out, no failed test | job status | re-run once |
| Group red on `Stock browser e2e`, "does not support chromium" | `runs-on:` image | section 5 |
| Tag stale after revert | `git push origin :refs/tags/ci-main-red` | report why |

## 7. QA is hours behind main (CD starvation, GH #1602)

With about 6 merges an hour and a push CI of 20+ minutes, the tip's own push run is almost never
green when an older run fires `CD (QA)`. `scripts/cd_qa_decide.sh` (the "tip rule", GH #2622)
deploys only the current tip and only when the tip's own push run is green, so it skips nearly
every run and QA goes stale ("deploy=false, tip run in_progress" is the normal outcome, not a
fault).

**Why "deploy the newest green ancestor" is not built.** The remote deploy is `git pull` on main:
the forced SSH command takes no sha (design `gh2622-ci-push-concurrency-and-cd-tip.md`, F3 and
section 8 reject pinning through `SSH_ORIGINAL_COMMAND`). Whatever the decision script picks, QA
ends up at the tip. A green ancestor therefore cannot be deployed alone, and using it to authorize
deploying a pending tip would deploy a commit whose push run is not green. Ruling OQ-1 allows
that only for the race where main moves after the decision (section 3(v), "for this git-pull race
only"), not as a policy. The tip rule is kept unchanged.

**Options that keep the green requirement (need an owner decision, not part of this change):**
1. *Merge pause window*: the queue stops merging for one push-CI duration (about 25 minutes) at
   set times; the tip turns green, CD deploys it. Cheapest; lowers throughput during the window.
2. *`qa-stable` pointer*: a job moves a ref to the newest commit whose push run is green; the
   remote deploy checks out that ref instead of pulling main. Needs a change to the forced
   command on the QA host (infra) and a design record superseding F3/section 8.

Until one is chosen, to put QA on a current build, wait for a quiet period or ask for a pause.

## 2026-11-10 (T-1614, B4#9): frontend and mobile gates follow the path rules on push

Measured over the last 30 `main` runs: by the repo's own rules the mobile gate would have been skipped
in 28 and the frontend gate in 24. Saving about 10.6 job-minutes per main push (6.3 mobile + 4.3
frontend, about 8 % of a full run); wall time barely changes. Backend stays always-on on push (ISS-0840).
Details: `docs/status/ci-minutes-20261110.md`.

## 8. The nightly browser e2e is red (T-1997)

The workflow `.github/workflows/stock-e2e.yml` runs every night (cron `47 1 * * *`) and on
`workflow_dispatch`: all GATE B specs (stock, stock print, assets print) plus the relogin spec,
with no path filter. When that run on `main` ends red, job `nightly_signal`:

- force-updates the tag **`e2e-nightly-red`** to the tested sha;
- opens, or comments on, one open issue titled **"nightly e2e red"**, label `main-fix`, with the
  failed spec names and the run link.

A green nightly deletes the tag and closes the issue. A cancelled run changes nothing. The signal
does **not** stop the merge queue (`ci-main-red` in section 2 does that).

Watch it: `git ls-remote origin refs/tags/e2e-nightly-red` (a line means red; the sha is the tested
commit) and `gh issue list --label main-fix --search '"nightly e2e red" in:title'`.

Who fixes it: a `main-fix` task at prio 1 (the operator queues it from the issue). Read the run's
artifact `stock-e2e-results` (traces, `error-context.md`) before the log; do not re-run as a fix.
Re-check with `workflow_dispatch` on `main` after the fix lands.
