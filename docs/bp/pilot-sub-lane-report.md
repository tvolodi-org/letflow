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
- Route chosen by this task: BP-SUB-01 and BP-SUB-02 are listed in `test/uat/pilot-scenarios.txt`, so the pilot
  leg (`uat_smoke.sh`, list read from the merge commit) plays both on every smoke, each on the tenant of its own
  `dry_run` block, with its own verdict line. Trade-off: neither scenario has ever been played, so the first
  smoke can be red, and from then on every merge's smoke depends on both. A red is read by its class line first;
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
- Where the report lives: this file is in the product's `docs/bp/`. If the PM meant the team repository's
  `project/` directory, the operator has to queue a lab task for a copy.
