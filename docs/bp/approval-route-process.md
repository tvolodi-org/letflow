# The approval route: business process rows and the held tasks

Task T-4208. Owner OK (PM 7 Dec 2026): option B of [approval-route-analysis.md](approval-route-analysis.md), in two slices.
This is a core change (D-253): the owner sees it. DOCS ONLY: no code, no test, no tenant. Examples are invented.

## The rows

| BP id | Slice | In one line | Walkthrough script (blocked until the build merges) |
|---|---|---|---|
| BP-PLATFORM-39 | 1 | One stage; who = a role or a person; how many = 1 or N; a "no" stops the route; HR default: doer and approver the same person = one action, two logged facts | test/uat/processes/BP-PLATFORM-39-approval-route-one-stage.json.draft (design only: the static check refuses routes that do not exist yet; the build task renames it to .json and lifts the marker) |
| BP-PLATFORM-40 | 2 | Several stages in order (operator, specialist, boss); a "no" at any stage stops the route; stock and assets move to routes one module at a time | test/uat/processes/BP-PLATFORM-40-approval-route-stages.json (part 2A steps live; run-time steps s2-s4 blocked until parts 2B/2C) |

Both rows are `planned` (no code, so no code_refs). The functions are PLANNED names, to be confirmed by the build task:
`Letflow.Approval.Routes.put_route`, `start_stage`, `decide`, `advance`, `migrate_module`; permission `ApprovalRoutesManage`
(TENANT_ADMIN only, like `ApprovalRulesManage`); settings route `PUT /approval-routes/:module`. The existing function
`Letflow.NumberSequences.allocate` (lib/letflow/number_sequences.ex) is used unchanged: the document takes its number only
after the last stage approved (HR rule A-26), and a stopped route takes none.

## What the platform has today (read on main, 7 Dec 2026)

- `HUMAN_TASK` addressed to a role: lib/letflow/definitions/graph.ex (CHK-09 block).
- "A different person": `distinct_from`, lib/letflow/engine/separation_of_duties.ex.
- The four-eyes switch per process step: lib/letflow/approval_rules.ex; routes lib/letflow/routers/approval_rules.ex::GET /api/v1/approval-rules and :38.
- The approval step (gateway): lib/letflow/engine/approval_step.ex (`four_eyes_required`), :92 (`self_approval`), :128 (`evidence`).
- `RowApproval`: lib/letflow/row_approval.ex, two hard-coded approvers, no caller. Not a base.
- Missing: a route or stage object, "how many", "N of M", a setting per module.

## The held tasks (one line each)

- **T-3030** (BP-PLATFORM-14 PROMOTE-2, the approval step, "a task only another person may complete"): REPLACED. The route's stage is that step, with who and how many; do not build it as a one-off for promotion. Promotion then points at a route.
- **T-3031** (seeded definition `platform.promote_definition` and its start function): REWRITTEN. It stays, but its approval node becomes a route stage instead of a hand-drawn task; wait for slice 1.
- **T-3032** (the BP-PLATFORM-14 row, catalog seed): REWRITTEN. The row text changes to name the route; the work is small and follows T-3031.
- **T-3033** (runner scenario BP-PLATFORM-14): REWRITTEN. Same walk, but the approval step is played through the route; follows T-3032.
- **T-3049** (D-204 P6, scenario BP-STOCK-45 and the "module family" template step): LEFT. It walks the stock four-eyes setting as it is today; slice 2 moves stock to routes later and then edits that scenario.
- **T-3663** (assets, the author withdraws their own pending request, D-224): LEFT. Withdrawing is the author's act and is not an approval; the route only has to let a withdrawn document leave its stage.
- **T-3770** (404 instead of 500 for an unknown promotion source): LEFT. An error mapping in the tenants router, unrelated to approval.

## The two build tasks for the operator to queue (after this page merges)

1. **Slice 1: feat(platform): approval route, one stage, one approver or N, a "no" stops the route (BP-PLATFORM-39)**. Core: the route and stage objects per tenant and module, the counting rule, who-resolution, the one-action option, `ApprovalRoutesManage`, the settings screen. First user: HR.
2. **Slice 2: feat(platform): approval route, several stages in order, move stock and assets to routes (BP-PLATFORM-40)**. Follows slice 1 (`after`); touches the same files as slice 1, so never in parallel. Moves one module per change. A new permission atom moves about 15 pins; a new route moves the route-count pins.

Open owner questions that the rows treat as assumptions (Q2 different people, Q3 a "no" stops at once) and that are not decided here:
Q4 return to an earlier stage, Q5 "manager of the author", Q6 a deputy when the Chief HR Officer is absent, Q7 the old per-step four-eyes switch
next to the new per-module route (see approval-route-analysis.md section 9).

**Slice 2 split (T-4220, REQ-918).** 2A (done): stored 1..5 ordered stages, `distinct_from_earlier`, `stage_conflict`, pure `Routes.route_state/2`. 2B: run-time for N stages (absorbs slice 1 part B), after 2A. 2C: assets port (the first module), after 2B. 2D: settings screen, after 2A. 2E: stock port, after 2C. Owner question Q7 (the per-step four-eyes switch next to the route) must be answered before 2B/2C are designed. 2B is built (T-5064, `lib/letflow/approval/stage.ex`); 2C to 2E are not built.
