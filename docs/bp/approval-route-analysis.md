# Standard approval route: what the platform has, three options, a recommendation

Analysis for the owner (D-265, note 1). Recommendation to the owner, not a decision. Docs only: no code, no test,
no tenant, no module install, no build task before the owner's word (D-261, D-253). Task T-4188.
Read on origin/main of 7 Dec 2026; every file named below was opened.

Legend: **V** = verified by reading the file. **G** = analyst's judgement. **O** = open question for the owner.

## One-page summary

**The owner's note.** About 90 percent of document processes need approval by one person, by two, by N, or (hard
cases) by a fixed route such as operator, specialist, boss. For HR the start is one person who does and approves
in one action (D-262 point 9).

**What the platform has today (V).**
- A process can have a person's task (`HUMAN_TASK`) addressed to a ROLE, a "second person must differ" rule
  (`distinct_from`), and a per-tenant switch for that rule (four eyes ON or OFF). Two or three stages in a fixed
  order can be drawn as a chain of tasks. Parallel approvers can be drawn with a parallel gateway.
- It has NO single approval concept. "By one", "by two", "by N" and "in a route" are each drawn by hand as a
  process picture, and each module that needs approval (stock, assets, procurement) did it its own way.
- It has NO "N of M must approve" counting step. The only two-approver code, `Letflow.RowApproval`, is an early
  experiment with the two names hard-coded (finance and ops) and no caller anywhere in `lib/`.
- The approval switch (four eyes) knows only "same person may or may not approve". It does not know "how many".

**Options.**
- A. Leave it as is: every module draws its own process. Cheapest now, the owner sees many different pictures.
- B. A shared "approval route" concept in the core: a route is an ordered list of stages; each stage names who
  (a role or a person), how many must approve, and the outcome. A module only points at its route.
- C. Smaller step: a library of ready process templates ("one approver", "two approvers", "three-step route")
  that a tenant copies; no new concept in the engine.

**Recommendation (G): option B, built in two slices.** Slice 1 gives "one stage, who, how many" and the HR default
(one stage; the same person does and approves in one action). Slice 2 adds several stages. Option C is a good
bridge only if the owner wants something before the core change. Reason: the owner wants the same behaviour in
every module and one place where an installation changes it (D-262 point 9 says approval is a setting per module).

**What must change in the core (the owner sees it, D-253):** one new core concept (route and stage), one new
counting rule ("how many of these must approve"), one place where a stage resolves "who" at run time, and the
settings screen. Everything about WHO is in a stage, HOW MANY, and WHICH route a module uses stays configuration
in the tenant.

Open questions are at the end (section 7).

## 1. What the platform already has

| # | Capability | Where (V) | What it does for approval |
|---|---|---|---|
| 1 | Step types: `START`, `END`, `HUMAN_TASK`, `SERVICE_TASK`, `EXCLUSIVE_GATEWAY`, `PARALLEL_GATEWAY`, `TIMER`, `SUB_PROCESS` | `lib/letflow/definitions/graph.ex:201-208` (type `node_type`) | The pieces from which any route is drawn. There is no approval step type. |
| 2 | A person's task addressed to a role: every `HUMAN_TASK` must carry a non-empty `role` (check CHK-09) | `lib/letflow/definitions/graph.ex:1209` (comment of CHK-09); roles bound to groups: `lib/letflow/definitions/role_binding.ex` | "Who" is a role name of the tenant; whoever holds it may take the task. A task can also be claimed, assigned and reassigned. |
| 3 | Claim, assign, reassign of a task | `lib/letflow/tasks.ex:549` (`claim_task`), `:901` (`assign_task`), `:979` (`reassign_task`) | Lets a boss hand a task to a named person. |
| 4 | "A different person must approve": the step attribute `distinct_from` (list of earlier steps) | `lib/letflow/engine/separation_of_duties.ex`; used by stock opening and quick count (`priv/modules/stock/pack.json:482`, `:560`) and asset opening (`priv/modules/assets/pack.json:443`) | The person who did step X may not do this step. Compares user ids, never roles. |
| 5 | Tenant switch for rule 4 (four eyes ON/OFF per process and step); a new tenant defaults to OFF | `lib/letflow/approval_rules.ex`; routes `GET /approval-rules`, `PUT /approval-rules/:definition_name/:node_id`; design `docs/design/four-eyes-switch.md` | One administrator may then approve their own work; the engine writes an audit row `task.self_approved`. |
| 6 | Approval as a gateway on a parameter: two core calls `approval.four_eyes_required` and `approval.record_self_approval` | `lib/letflow/platform_functions/approval_family.ex`; run time `lib/letflow/engine/approval_step.ex` | The OFF branch has no click: the self-approval is recorded and the posting goes on. This is today's closest thing to "execute and approve in one action". Design: `docs/design/module-process-conversion.md` section 2.3. |
| 7 | Evidence of approval before a posting: the engine checks a completed approval task by another person, or a self-approval audit row | `lib/letflow/engine/approval_step.ex` (`evidence/4`) | A posting can not run without an approval on record. |
| 8 | Parallel split and join | `lib/letflow/engine/transition.ex` (events `parallel_join_fired`, `parallel_join_cancelled`) | Two approvers at once can be drawn. The join waits for ALL branches; there is no "any 2 of 3". |
| 9 | Waiting and escalation of a task: `escalation_timer_duration` with `escalation_role` (both or none); reminder role | `lib/letflow/definitions/graph.ex:510` (CHK-21); `role_binding.ex` | A task nobody takes goes to another role after a time. |
| 10 | Notifications: a `SERVICE_TASK` with a `notify` attribute | `lib/letflow/definitions/notify_calls.ex` | Tells the next approver or the author. |
| 11 | Permission atoms for work on tasks and for approval: `TasksComplete`, `TasksWorkInScope`, and per module (for example `StockApprove`) | `lib/letflow/api/authorization.ex` (`:TasksComplete` at lines 372, 455, 560; `:TasksWorkInScope` at 425, 630) | "Who may approve" can also be a permission, not only a role name. |
| 12 | Approval of one version of a document, outside the engine: procurement records approve, reject or return of an exact version, refuses the requester (`:self_decision`) | `lib/letflow/modules/procurement/decisions.ex` (moduledoc: "holds no approval route, threshold, assignee or delegation logic: a process definition decides") | Shows the module is waiting for a core route; it explicitly leaves routing to the process. |
| 13 | An early two-approver experiment | `lib/letflow/row_approval.ex` (approvers `:finance`, `:ops`) | Hard-coded names, no caller: not a base to build on (V: `grep "RowApproval\." lib` finds only its own file). |

**What is missing (V, by the same reading):**
- no "route" or "stage" object; no field that says "how many approvers";
- no "N of M" count (the parallel join is all-of-all, row 8);
- no rule "approver is the manager of the author" (roles are tenant-wide names; org structure is not used for
  approval; `Letflow.Identity.ScopedApprovers` is a count for scope gates, not a router);
- no default "executed and approved in one action" outside the four-eyes OFF branch of row 6;
- the four-eyes switch is per process step, not per module; D-262 point 9 asks for a setting PER MODULE.

## 2. The shape tested against the options

One platform concept: **route = ordered stages; each stage has who (a role or a person), how many must approve,
and an outcome.** HR default: ONE stage, the Chief HR Officer, one approver, and when the doer and the approver
are the same person the two happen in one action.

Examples in business words (invented):
- by one: a route with one stage, who = a role, how many = 1;
- by two: one stage, how many = 2 (two different people of the role); or two stages of one person each;
- by N: one stage, how many = N;
- a fixed route: three stages in order, operator, then specialist, then boss, each one person.

## 3. Options

- **A. Status quo.** Each module keeps drawing its own process (as stock and assets did, and as procurement
  leaves to the process).
- **B. One route concept in the core.** Route and stage become a platform object; the engine counts approvals per
  stage; a module names its route; the tenant edits stages.
- **C. Templates only.** The platform ships three or four ready processes (one approver, two, N parallel with an
  all-must-agree join, a three-step chain). A tenant copies the one it needs (the rule of D-221: a shipped
  process is not changed, a tenant changes its copy).

## 4. Comparison

| | A. Status quo | B. Route concept in the core | C. Ready templates |
|---|---|---|---|
| What the owner sees | A different picture in every module; an administrator must understand process diagrams to change "by one" into "by two". | One settings screen per module: pick the route, list its stages, say who and how many. The same words in every module. | A short list of templates; to change one the administrator copies it and edits a diagram. |
| What changes in the core | Nothing. | A new object (route, stage), a counting rule per stage, who-is-resolved-at-run-time, the migration of stock, assets and procurement to it, and the audit of every decision. Large. | A few shipped definitions and a way to copy them; "N" as a number needs either N drawn branches or a small counting rule. Small to medium. |
| "By N" and "N of M" | Not possible without code. | Natural: the stage's "how many". | Only "all of the drawn branches"; "2 of 3" is not possible. |
| Fixed route | Drawn by hand each time. | Natural: stages in order. | Drawn from a template; fixed length. |
| Execute and approve in one action (HR default) | Only through the four-eyes OFF branch, per step. | A stage rule: when the doer is also the approver and the setting allows it, one action. | A template "one person does and approves". |
| Setting per module (D-262 point 9) | No. | Yes, a route per module. | By choosing which template the module points to. |
| Size in words | None. | Large: a core change plus moving three modules. | Small. |
| Risk | The modules drift apart; every new module repeats the work and the mistakes. | A mistake in the counting rule touches every module that uses it; the move of existing modules must keep running instances working. | The customer asks for something the templates do not hold and copies and edits, which is a fork per customer in small (the owner wants to avoid that, D-253). |
| What an installation configures | A process copy per change. | Route per module, stages, who per stage, how many, whether one person may do and approve. | Which template, and edits on a copy. |

## 5. Recommendation (G)

**Option B, in two slices; option C only as a bridge if the owner needs something sooner.**

Reasons:
1. The owner states the need as a pattern valid for about 90 percent of processes (D-265 note 1). A pattern that
   frequent belongs in the core, not in every module (D-251, D-252: the core follows the books; the books treat
   approval as a standard workflow pattern, see sources, section 8).
2. D-262 point 9 already asks for a setting per module. Option A cannot give it; option C gives it only by choice
   of a copy.
3. The platform already has the pieces (rows 2, 4, 5, 6, 7 of section 1). Option B is a join of them under one
   name, not a second system, which keeps the risk of the large change smaller than it looks.

Slices (words, not dates or numbers):
- **Slice 1, "one stage".** Route with one stage: who (role or person), how many (one, or N), and the HR default
  (doer = approver, one action). Replaces the four-eyes OFF branch as the user-facing setting, per module. HR is
  the first user and needs nothing more (D-262 point 9).
- **Slice 2, "several stages".** Stages in order, and the fixed route (operator, specialist, boss). Stock and
  assets then move from their hand-drawn pictures to routes, one module at a time.

## 6. What must change in the core, and what stays configuration

**Core (the owner sees it, D-253).** These cannot live in a tenant: they are engine behaviour.
1. The object "route" with ordered "stages", stored per tenant and per module. Reason: the engine must know it at
   run time; a diagram copy cannot count approvals. Options: new objects (preferred), or an attribute on
   `HUMAN_TASK` that carries "how many".
2. A counting rule: a stage is complete when the required number of different people has approved; a rejection
   or a return closes it (procurement already records approve, reject, return per version:
   `lib/letflow/modules/procurement/decisions.ex`).
3. Resolution of "who" at run time: a role, a named person, and later, if the owner wants, "the manager of the
   author" (needs the org structure of D-245, which the platform has as org units).
4. The rule "doer is also approver, one action" as a stage option, with the audit row that exists today
   (`task.self_approved`, `lib/letflow/engine/approval_step.ex`). Services, scripts and timers must never
   self-approve (the existing fence, kept).
5. One settings screen and the permission to use it (an administrator of the tenant; the HR officer for the HR
   module only, D-239).
6. Migration of existing approval pictures (stock, assets) and of running instances, in slice 2.

**Configuration (stays in the tenant).**
- which route a module uses; the stages; who and how many per stage; whether one person may do and approve;
  reminder and escalation times (row 9); the notification texts (row 10); the role names and who holds them.

**Not a core matter (G):** the legal wording and the printed form of an approved document. The director signs the
printed paper (D-265), so for HR "approval in the system" is the officer's action, and the signature is outside.

## 7. Owner note 2: localized business logic (one step, one algorithm in KZ, another in UA)

Asked here for analysis only; no design yet. What the platform has today (V): module settings and tenant settings
exist (for example the `approval_rules` and `ledger_settings`: `lib/letflow/ledger_settings.ex`); a tenant can copy
a process definition (D-221). What is open: a place where a step's algorithm is chosen by the tenant's country.
The same approach as in section 6 fits: the core offers an extension point ("which rule set for this step"), the
rule sets are configuration shipped per country (the books: standards such as ISO 9001 and local labour law differ
by country; the algorithm is data or a named, swappable function, not a fork). This is flagged for the owner; a
separate page should compare the two options (a rule table per country, or a swappable function per country).

## 8. Common practice and sources (D-251)

The practice: **workflow with approval stages (sequential, parallel, and N-of-M "quorum" approval) and separation
of duties.**
1. Workflow Patterns Initiative (van der Aalst, ter Hofstede, Kiepuszewski, Barros): patterns "Sequence",
   "Parallel Split", "Synchronization" and "Discriminator / N-out-of-M Join". Used for the stage and count model.
   UNVERIFIED: the exact pattern numbers were not re-checked for this page.
2. ISO/IEC 27001 control on segregation of duties (Annex A, "Segregation of duties"). The existing `distinct_from`
   rule is this control. UNVERIFIED: the clause number was not re-checked for this page.
3. Internal sources opened: `docs/design/four-eyes-switch.md`, `docs/design/module-process-conversion.md` (section 2.3).

Customization split: CORE = route, stage, count, who-resolution, one-action option. TENANT = which route per
module, the stages, the people, the numbers. Upgrade-safe: all tenant settings above (they are data).

## 9. Open questions for the owner

1. **Q1.** Is option B (route concept in the core, two slices) approved in principle, with option C only if
   something is needed earlier than slice 1?
2. **Q2.** "By N": must the N people be different persons of one role (G: yes, different people), or may one
   person approve N times?
3. **Q3.** Does a rejection by one approver end the whole stage at once, or only after the others have answered?
   (G: at once; procurement already records approve, reject, return.)
4. **Q4.** For a fixed route, may a later stage send the document back to an earlier one ("return")? To whom?
5. **Q5.** "Who" as "the manager of the author": wanted now, later, or never? It needs the org structure and
   a manager per unit.
6. **Q6.** HR: when the Chief HR Officer is absent, who approves (a deputy role, or the tenant administrator)?
7. **Q7.** Should the stock and assets four-eyes settings keep their per-step switch next to the new per-module
   route setting, or be replaced by it in slice 2? (They are a live setting today, D-144.)
8. **Q8.** Owner note 2 (localized business logic): should it be a separate analysis page now?
9. **Q9.** The two citations in section 8 are marked UNVERIFIED: shall the BA verify them before the page goes
   to the next stage?
