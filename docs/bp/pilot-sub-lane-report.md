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

None are recorded by this task: no run of the exit proof has been read yet. Each defect the two runs show
gets one small task of its own on the pilot track (D-178) and is listed here with its id.

## Exit proof (to fill from real output)

| Run | QA build | Scenario | Verdict line | Not run |
|---|---|---|---|---|
| 1 | | BP-SUB-01 | | |
| 1 | | BP-SUB-02 | | |
| 2 | | BP-SUB-01 | | |
| 2 | | BP-SUB-02 | | |

Both runs must carry the same build id and 0 steps not run. A merge that changes only docs does not call
for the smoke; the smoke plays a scenario only when the merge changes its `test/uat/processes` file, so the
runs need a merge that touches both scenario files (T-3312).

## Open owner questions

- QA proof on the real T-3096 stock bump (D-213/D-217) is the condition before the stock conversion
  reaches a production tenant, not before the go; it needs the bump itself, which no test-only change may
  stand in for.
- BP-SUB-01 and BP-SUB-02 sit on two different QA tenants (`sss-rehearsal2`, `qoimeks-qa2`);
  `qoimeks-qa2` has a known tenant-state class (T-2982, `definition_not_active`). A red from that class is
  not a scenario defect.
