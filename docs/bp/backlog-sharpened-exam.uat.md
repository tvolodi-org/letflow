# Exam sharpened backlog: acceptance as runner scenario outlines (T-4024)

Docs only, D-194: nothing was run, no scenario file edited, no QA call. These are plans, not results.
Input: `docs/bp/backlog-sharpened-exam.md` (the verdict of each NOTE FOR section). Read at `origin/main` after the merge of 4 Dec 2026.

READY set: **T-3788 (E1)** and **T-3789 (E2, ready after E1)**.
Excluded, verdict is "NEEDS A CHANGE OF THE ROW": T-3790 (E3) and T-3765 (E5). They get no outline here; the row must be changed first
(E3 split into BP-EXAM-03/04 and 05/06 and waits for the finished-session cleanup question; E5 needs the two real file names).

<!-- Scope: bilimbaga (the tenant with the exam module; the existing BP-EXAM files use it as dry_run.tenant). No new tenant or realm is asserted.
Actors: admin = actor-bilimbaga-admin (TENANT_ADMIN) and candidate = actor-candidate-user (CANDIDATE), the two actors of test/uat/processes/BP-EXAM-07-security-roles-and-crafted-input.json dry_run. A second candidate, and an actor of another tenant, are NOT in the roster: stated as gaps, none invented. Live login is UNVERIFIED, a precondition of the future run.
Host and screens: routes read in lib/letflow/modules/exam/router.ex (authoring routes at 262-272, sessions at 169-252); the assignment write routes and the assign panel do NOT exist yet (that is what E1 and E2 build). Screen: web/src/modules/exam/ExamBuilderPage.tsx and BilimBagaAdminPage.tsx.
Data: every id (exam, assignment, session) is created in the run and saved from the answer; no seed counts are asserted. The exam is disposable.
Executable: API steps are runner steps (do/expect/expect_refused/save/cleanup, scripts/uat/README.md). Screen steps need a browser script written by the runner author; there is no screen step kind in the JSON, listed as a runner gap.
Dry run: not run (D-194). -->

## Rules these outlines follow

- Runner shape read from `test/uat/processes/BP-EXAM-03-find-and-start-an-exam.json` (create the draft exam as admin, read as candidate,
  refusal as `expect_refused`, `cleanup` with `requires`) and `BP-EXAM-07-security-roles-and-crafted-input.json` (candidate refused on authoring routes).
- `present` (scripts/uat/README.md, the `{"present": true}` form) proves only that a key is there, not its value. Every step below that uses it says so in its **says**.
- Compare list entries by id or name read at run time, never by position. No fixed counts: "record the number of active rows at the start and compare".
- Standing rule D-251/D-252: core is the assignment record and its rules; tenant customization is who holds the permission and which audience kinds the tenant uses.
  Sources of the rule are those of the input page (ISO/IEC 23988, 1EdTech QTI/LTI, NIST RBAC), clause numbers UNVERIFIED; nothing is cited by clause here.
- Four-eyes: assignment is a single-admin write with no approval task (the input page names none); a four-eyes refusal case therefore does not exist. Said so, not invented.

## Actors

| Alias | Roster actor | Role | Used for |
|---|---|---|---|
| admin | actor-bilimbaga-admin | TENANT_ADMIN | assign, list, withdraw; the assign panel |
| candidate | actor-candidate-user | CANDIDATE | start an exam; refusals on the write routes |
| anonymous | the runner's `anonymous` actor (README "The anonymous caller") | none | missing-credential refusal |

## T-3788 (E1) — assignment write route: assign, list, withdraw

Requirements it proves (input NOTE FOR T-3788, acceptance a to d): REQ ids are not named by the input page; none is invented here.
Permission under test: the page proposes reuse of `ExamAuthoringWrite` (decision for the PR, not decided here). Whatever atom is chosen, the admin holds it and the candidate does not.
Route paths below are PLACEHOLDERS (`<assignments route>`): the route does not exist on main yet; the future runner author takes the real path from the merged router. Body keys are the ones the reader already uses: `exam_id`, `assignee_type` (`all`, `user`, `group`, `org_unit`), `assignee_id`, `active` (`session.ex` `check_assigned` and `assignment_matches?`).

Setup (the scenario creates its own data; the same shape as BP-EXAM-03 step s1):

| Step | Actor | Does | Expect | Save | Says |
|---|---|---|---|---|---|
| A0 | admin | create the exam as a draft through the authoring route (as BP-EXAM-03 s1) | 201, `$.record_id` exists | `exam_id` | A disposable exam exists for this run only. |
| A0b | admin | make the exam startable: PUT the full exam record through the authoring route (`PUT /authoring/:entity_type/:record_id`, router.ex) with `status` `active` and no availability window (leave `available_from` and `available_until` empty, or set them around now at run time) | 200; a read shows `status` active | | The exam is open for sitting. `Session.create_txn` (lib/letflow/modules/exam/session.ex) checks assignment, then `check_exam_status` (only `active` passes; draft answers `exam_not_active`), then `check_availability_window`. Whether an active exam also needs questions to start is UNVERIFIED: read the start path and BP-EXAM-04 before writing; if questions are needed, add the authoring steps first, else mark A5, E-2 and A9 BLOCKED-by-environment. |
| A1 | admin | read the candidate's own id from the answer of a read the candidate can make (the sessions "mine" or the profile read; confirm the route when writing) | 200 | `candidate_id` | The assignment is aimed at the one candidate the roster has. |

Happy path:

| Step | Actor | Does | Expect | Save | Says |
|---|---|---|---|---|---|
| A2 | candidate | try to start a session on the exam before any assignment | refused 403 (the existing `not_assigned` path; it refuses for the assignment reason because `check_assigned` runs before the status and window checks, so this holds even on a draft) | | Without an assignment the candidate cannot sit the exam. |
| A3 | admin | create an assignment: audience `user`, id `candidate_id` | 201, `$.record_id` exists (present: the id is there, its value is read, not compared) | `assignment_id` | The administrator assigns the exam to one person. |
| A4 | admin | list the assignments of this exam | 200; the list contains `assignment_id`; the row has `active` true and the `exam_id` of this run | | The assignment shows as active, only for this exam. |
| A5 | candidate | start a session on the exam | 201 and a session id (the existing BP-EXAM-03 expectation: no answer key in the answer) | `session_id` | After assignment the candidate can start. |
| A6 | admin | repeat step A3 with the same audience and the same idempotency key | the same `record_id` as A3, or a documented duplicate answer; the list holds exactly one active row for that audience (compare to the count read in A4, not to a literal) | | Assigning twice does not create a second active right. |
| A7 | admin | withdraw `assignment_id` (sets inactive; never a generic delete) | 200 | | The right is withdrawn and kept as a record. |
| A8 | admin | list again | 200; `assignment_id` is still readable with `active` false | | Withdrawal is a flag, the history stays (the input page: "withdraw = write active false"). |
| A9 | candidate | start a new session on the exam | refused 403 (with the exam active and in its window from A0b, the only remaining reason is the withdrawn right, so this step proves that withdrawal removes it) | | After withdrawal the candidate cannot start again. |

Empty and maximum cases:

| Step | Actor | Does | Expect | Says |
|---|---|---|---|---|
| E-1 | admin | list assignments of a fresh exam before any assignment | 200 and an empty list (the list key is present; `present` does not prove emptiness, so the runner also compares the length to 0 with `equals` and a default of 0) | An exam with no assignment shows an empty list, not an error. |
| E-2 | admin | audience `all` on the exam (exam active from A0b) | 201; the candidate can start (the `all` branch matches everyone) | The widest audience works. |
| E-3 | admin | assign more rows than the page can hold in one answer: repeat with distinct `group` audiences up to the list limit the route documents | list answers with its documented page limit and a next-page marker; no 500 | The maximum list size is bounded. The limit is read from the merged route, not assumed. |

Refusal cases (each step is wholly refused; `expect_refused`):

| Step | Actor | Does | Expect |
|---|---|---|---|
| R1 | candidate | assign (create) | 403 |
| R2 | candidate | list assignments | 403 |
| R3 | candidate | withdraw `assignment_id` | 403, the body identical to R1 and R2 (same text and code) |
| R4 | anonymous | each of the three routes | 401 (the anonymous actor exists in the runner; confirm it covers a tenant module route before use) |
| R5 | admin | assign on an exam id that does not exist (a well-formed unknown UUID) | 404 |
| R6 | admin | audience `user` with an id that is not a UUID | 422 |
| R7 | admin | audience `group` with a well-formed UUID that is not a group of the tenant | 422 or 404 (the merged code decides; read it, do not guess) |
| R8 | admin | body with a key outside the schema | 422 |
| R9 | admin | audience `org_unit` while the org module is not installed on the tenant | 422 (the reader matches nobody, `session.ex` `org_unit_assignment_matches?`; precondition: the tenant has no org module, otherwise mark BLOCKED-by-environment) |
| R10 | admin | body that is not a JSON object (a string or empty body) | 4xx, never a 500 (INV-8) |

Not a refusal, a check after R1 to R10: read the exam back; it is unchanged by the assignment routes (compare to the read of A0b).

Two refusals the roster cannot show: another tenant's admin on this tenant's exam (INV-1 / INV-10 negative test) and an unassigned second candidate.
Both need an actor the roster lacks. They are runner gaps below; the Elixir route test carries them until the roster has the actors.

Cleanup (every created object removed, with `requires`):

| Step | Actor | Does |
|---|---|---|
| C1 | admin | withdraw `assignment_id` if still active, `requires: [assignment_id]`, accepted status 200 or 404 |
| C2 | admin | delete the draft exam through the authoring route (the BP-EXAM-03 cleanup c1 accepts 200, 404, 409, 422) |

What the cleanup cannot restore: a started session on the exam (A5) has no delete; the exam delete may answer 409 while a session exists.
The scenario says so in its description and accepts 409, and does not claim a restored state it cannot reach (the same limit the input page names for E3).

## T-3789 (E2) — assign-exam screen (ready after E1)

Requirements it proves (input NOTE FOR T-3789, acceptance a to d). Screen: a panel inside the exam builder, no new nav item.
Gap named by the input page: `BilimBagaAdminPage.tsx` shows the note `entities.admin.landing.examAssignmentGap` (testid `bilimbaga-exam-assignment-gap-note`) and the same text exists in en, ru and kk at `web/src/i18n/entitiesMessages.ts`.
Check on a business label: a text check uses only a label that exists in the catalog; the labels of the new panel do not exist yet, so the steps below say "the label from the panel's own message key" and the runner author looks it up after E2 merges. No label is named here.

Steps (browser script, written by the runner author; one `present` per visible element, each with its own says):

| Step | Actor | Does | Check after the step | Says |
|---|---|---|---|---|
| S0 | admin | create the draft exam by API (as A0) | 201 | The exam to assign exists. |
| S1 | admin | sign in and open the exam in the builder | the assign panel is present (`present`: the panel exists, not that it holds rows) | The administrator finds assignment on the exam's own page. |
| S2 | admin | read the empty state | the empty-state element of the panel is present, no rows | An exam with no assignment says so instead of an empty table. |
| S3 | admin | pick the audience kind `group` (always offered) and a group of the tenant (a group read from the tenant at run time) and confirm | a new row appears whose audience equals the picked group (compare by id read at run time) | The administrator assigns a group and sees it. |
| S4 | admin | check the audience picker | `org_unit` is offered only when the org module is installed on the tenant; with no org module it is absent | The picker lists only the kinds the tenant has. |
| S5 | admin | withdraw the row and confirm in the confirmation | the row leaves the active list; the API list (as A8) shows it with `active` false | Withdrawal asks for a confirmation and keeps the record. |
| S6 | admin | open the admin landing page of the exam application | the old gap note (testid above) is absent | The "assignment not available" note is removed with its three catalog keys. |
| S7 | candidate | sign in and open the exam list | no assign panel, and no route to it | A candidate never sees the panel. |

Refusal and state cases:

| Step | Actor | Does | Expect |
|---|---|---|---|
| SR1 | candidate | open the builder address directly | refused or redirected, no panel (the module guard of the route decides: read `web/src/router.tsx` for the exam routes before writing the step) |
| SR2 | admin | the route answers 403 (the grant is removed in a fixture) | the standard error state of the query boundary shows, not an empty list |
| SR3 | admin | the list read is slow or fails once | loading and error states render |
| SR4 | admin | a list at the maximum the route returns | the panel pages or scrolls; no row is cut off at 390 px |

Visual evidence (this is the E2 acceptance d, and belongs to the implementer's `shots/` matrix, not to the runner): 1440 and 390 px, light and dark, en, ru and kk.
Every state above (empty, filled, confirm dialog, 403, loading) is one row of that table.
The outline records it only so the scenario author does not duplicate it.

Cleanup: as C1 and C2 above.

Input-page corrections carried here: E2's "pick candidates" needs a user-search read route. If none exists in `web/src` at implement time, the first slice assigns by group only,
and S3 and the user branch of R6 stay on the API (E1) only. Check `web/src` for an existing user picker before writing S3 for `user`.

## Runner gaps (what the runner cannot express today)

1. A screen step kind: the process JSON has API, wait and login steps only; the screen steps S1 to S7 need a browser script (the instruction of the role: the runner writes its own browser script). No JSON step with `present` of a DOM element exists. Status: gap for E2.
2. A second candidate (unassigned) and an actor of another tenant: not in the roster; the cross-tenant and unassigned-user refusals stay in route tests. Open a roster request, do not invent actors.
3. An absent credential, 401: the runner has an `anonymous` actor (scripts/uat/README.md, "The anonymous caller"), whose README sentence reads "It is for the public routes (`/api/signup`, T-2749)". That sentence names public routes only, and the input page says a missing-credential 401 is "not a runner step yet"; the two do not settle whether it works on a tenant module route. The first run must confirm it works on a tenant module route. UNVERIFIED until then.
4. Reading a candidate's user id without a profile route: if no read returns it, saving `candidate_id` (A1) is a gap; the fallback is audience `all` (E-2) for the happy path and `user` only in the API route test.
5. Withdrawn-row check "still readable": depends on whether the list route returns inactive rows; the answer shape is decided by E1, so A8 is written after E1 merges.
6. A deterministic empty-versus-present check: `present` is true for an empty list. The runner needs the length rule (`equals` with a default of 0) for E-1; use it and say so in the step's says.
7. A role-grant change in a fixture (SR2): the runner has no step that removes a grant. Use the Elixir test for the 403 state; the screen state is shot in the harness.

## Process notes

- Number the new files after `git fetch` and a grep of `origin/main` and open branches for the next `BP-EXAM-` id; a process file must also be in a chain (`check_catalog`).
- Checks not done: no `check_catalog.py`, no `check_processes.py`, no dry run (D-194).
- Source revision of the cited lines: the worktree merge of `origin/main` on 4 Dec 2026. Lines `router.ex`, `session.ex` `check_assigned`, `web/src/modules/exam/BilimBagaAdminPage.tsx` were opened for this page.
