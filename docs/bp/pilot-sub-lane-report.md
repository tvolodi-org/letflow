# PILOT-SUB lane report (D-205, task T-2850)

Status: **lane NOT closed.** The exit proof is two engine smoke runs of BP-SUB-01 and BP-SUB-02 on ONE
QA build, each with the residue check and 0 steps not run. Those runs happen after merge and deploy, by the
engine (no hand run, D-194). This file holds no verdict line yet: a line is added here only by quoting the
real `uat_smoke verdict:` output of the runs, never by writing it from memory.

## What was built (merged on main)

| Task | PR | Result |
|---|---|---|
| PILOT-SUB-4 | #5159 | designer: pick a child definition for a SUB_PROCESS node, show its inputs/outputs, test before activation |
| build 1 (G-SUB-1, G-SUB-2) | #5178, #5181 | module-only definition includes its transitive children for start and for refused completion keys |
| build 2 (G-SUB-4, G-SUB-3b) | #5305 | stock handler `prepare_writeoff`, create-and-issue document API in HandlerWrites |
| build 3 (SUB-3) | #5380 | parent `stock_receive_inspect` in the stock pack, lazy activation (G-SUB-5), cancel from the top (G-SUB-6) |
| PILOT-SUB-5 | #5496 | composite "receive with inspection" + scenario `test/uat/processes/BP-SUB-01-receive-with-inspection.json` (tenant `sss-rehearsal2`, 22 steps) |
| PILOT-SUB-6 | #5518 | composite "fixed asset acquisition containing commissioning" + scenario `BP-SUB-02-fixed-asset-acquisition.json` (tenant `qoimeks-qa2`, 11 steps) |

Children stay wrappers (D-204 conversion is not a condition of this lane).

## Defects found by the lane

- Engine gap (found by this lane, class D-178, own p1 task on the pilot track, to be queued by the operator:
  the id is not known when this file is written): the smoke of the task that wrote a scenario file did not
  play that file. T-2848 (BP-SUB-01): `state/tasks/T-2848/runs/uat_smoke-1796389162.log` prints the pilot
  change line and no `scenario change:` line. T-2849 (BP-SUB-02): `state/tasks/T-2849/runs/uat_smoke-1796474954.log`
  skipped itself as a docs/lab-only diff although its merge changed `lib/letflow/modules/assets/*` and added the
  scenario file. Consequence: no engine smoke had ever played either composite scenario, so the exit proof was
  unreachable by the changed-scenario route.
- Route chosen by this task: BP-SUB-01 and BP-SUB-02 are listed FIRST in `test/uat/pilot-scenarios.txt`, so the
  pilot leg of `uat_smoke.sh` (list read from the merge commit) plays each on the tenant of its own `dry_run`
  block, with its own verdict line. The leg runs only when the merge touches a pilot path or the task's
  application is `platform` (`pilot_change`, uat_smoke.sh). The two exit runs come from the smokes of two
  consecutive such merges on one QA build: the QA build must carry the merge commit, so the smoke of the first
  merge can run on the build of the second. The scheduled nightly cannot produce them: it plays only
  realm-creating scenarios (nightly_realm_run.sh), and `uat_nightly.py check` answers "no" for both composites.
  The operator watches for the `uat_smoke verdict: BP-SUB-0N` lines of those smokes.
- Budget arithmetic (a leg is played only when `need <= left`; `need = max(590, declared waits + 300)`; the
  declared waits are the `wait_task` bounds of steps AND cleanup, as `declared_wait_seconds` sums them; `left` is
  at most 840 s = budget 900 minus the 60 s summary reserve, and wall clock, tenant-lock waits included, eats it):
  - BP-SUB-01 had ten `wait_task` bounds of 60 s = 600 s of waits, so need = 900 s > 840 s: never playable at any
    position. The ten are seven in steps (a4, a5, b4, b5n, b5, b7, b8) and three in the cleanup (c1b, c2b, c3b).
    All ten are now 30 s (the runner's default) = 300 s, so need = 600 s. BP-SUB-02: 240 s of waits, need = 590 s.
  - Condition for the FIRST id: at least 600 s left when its leg starts. If the merge also changes `scripts/uat/`
    (this one changes `scripts/uat/tests/test_pilot_list.py`, so the classifier sets `runner_change`), the runner
    leg (BP-01 on every smoke tenant) runs BEFORE the pilot leg and the lock waits (233-403 s in real logs) come
    out of the same budget: then BP-SUB-01 can be refused. Condition for the SECOND id: 590 s still left after the
    first leg, i.e. the first leg must finish within 840 - 590 = 250 s (measured pace of the pilot: 51 steps in
    213 s, so BP-SUB-01's 29 steps are expected near 120-150 s). Order BP-SUB-02 first leaves 240 s for the longer
    leg, BP-SUB-01 first leaves 250 s for it: the current order has the larger margin.
  - A refusal reads `not run: the scenario needs NNNs, the smoke has NNNs left` (class not_run, smoke_cap); the
    smoke still exits PASS, so a clean smoke with that line is NOT an exit run: the line must be absent and the
    verdict line present with 0 not run.
  - A cleanup wait that times out reds the scenario and leaves residue (worse than a refused leg). The three
    cleanup waits were halved with the step waits; if a cleanup wait times out in the first real run, raise only
    that wait and re-check the bound.
  - BP-PLATFORM-25 WILL NOT RUN while the two ids head the list: it needs 720 s and at most 840 minus the two
    composite legs is left (under 120 s, since their declared waits are 300 s + 240 s). Nothing replaces it, and
    its cleanup (c9-c11: the platform tenant's janitor for throwaway definitions, DRAFT platform.register_tenant
    and the retention of throwaway tenants) does not run either. BP-PLATFORM-24 and BP-DESIGNER-34 were already
    not run for budget. All of this ends when the lane closes and the two ids leave the list.
  - Trade-off: neither scenario has ever been played, so the first smoke can be red; read the class line first;
    fix only what two runs show, one small task each.
- Defects shown by the two runs: none read yet (the runs come after the merge).

## Exit proof (to fill from real output)

Two blocks of the task text carry an exit condition, and both are live:

1. D-205 (PM 26 Nov): the engine's smoke runs BP-SUB-01 and BP-SUB-02 TWICE in a row on ONE QA build with the
   residue check, 0 steps not run; the verdict lines are quoted here and in the PR text. This is the table below.
2. D-213/D-217 (PM 28 Nov): the QA proof on the REAL T-3096 stock bump (open work, plan and upgrade,
   definition-health, rc-sss with 0 not run, sss-rehearsal2, ensure-seeds in the sequence if needed) is the
   condition before the stock conversion reaches a PRODUCTION tenant, not before the go. "This QA proof is
   T-2850's exit proof." Note: `test/uat/chains/rc-sss.json` carries BP-01..BP-09, not BP-SUB-01; the composite is
   in `rc-stock-documents.json` and `rc-bp-assets.json`. No test-only stock bump goes to QA.

| Run | QA build | Scenario | Verdict line | Not run |
|---|---|---|---|---|
| 1 | | BP-SUB-01 | | |
| 1 | | BP-SUB-02 | | |
| 2 | | BP-SUB-01 | | |
| 2 | | BP-SUB-02 | | |

Both runs must carry the same build id and 0 steps not run. Lines are quoted only from real
`uat_smoke verdict:` output.

## Open owner questions

- QA proof on the real T-3096 stock bump (block 2 above) needs the bump itself; no test-only change may stand
  in for it. Which smoke carries it, and when, is the PM's call.
- BP-SUB-01 and BP-SUB-02 sit on two different QA tenants (`sss-rehearsal2`, `qoimeks-qa2`). The known class
  T-2982 (a `definition_not_active` 409 on `qoimeks-qa2`) was recorded on the STOCK leg only (BP-01 s2,
  stock_receipt); BP-SUB-02 has assets legs, so a red there is not covered by that class until proven so.
- Where the report lives: this file is in the product's `docs/bp/`. The copy in the team repository's `project/`,
  with the two runs' verdict lines, is the lane's closing step (a lab task for the operator, after the runs exist).
