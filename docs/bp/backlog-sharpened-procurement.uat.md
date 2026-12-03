# UAT scenario outlines for the READY items of the area procurement (T-4028, 4 Dec 2026, docs only)

Input: `docs/bp/backlog-sharpened-procurement.md` (T-3931). Read against origin/main of 4 Dec 2026. Nothing was run on QA,
no scenario file edited, no product code touched (D-194). Rule D-251/D-252: core as in the books, tenant customizes; the
sources are S1..S4 of the input page (ISO 9001:2015 8.4, ISO/IEC 27001:2022 control 5.3, Monczka et al., WCAG 2.2 /
ISO 9241-210); clause numbers beyond those titles are UNVERIFIED and none is invented here.

## 0. Which items are READY (verdict line of the input page)

| Item | Verdict | Outline below |
|---|---|---|
| T-3832 approval screen | READY after T-3830 | section 1 |
| T-3833 officer, supplier, reference, cancel | READY after T-3830 | section 2 |
| T-3829 expose `update_draft/4` | READY | section 3 |
| T-3830, T-3831, T-3807 | NEEDS A CHANGE OF THE ROW | not outlined (no READY verdict) |

## 0.1 Style and facts shared by the outlines

- Style of `test/uat/processes/BP-PROCUREMENT-02-decide-a-request.json`: steps with `actor`, `do` (api, path, body), `expect`
  (status, `json` paths) or `expect_refused` (status, code), `save`, and `cleanup`. Business language only in the text of
  the real files; ids and paths below are for the writer.
- Actors (roster, tenant `qoimeks-qa2`): `admin` = qoimeks-qa2-admin (TENANT_ADMIN, holds Write, Decide, Read, LineRecord),
  `admin2` = qoimeks-qa2-admin2 (account is a UAT assumption, to be confirmed by the process owner, as in BP-PROCUREMENT-02),
  `storekeeper` = qoimeks-qa2-storekeeper (holds no procurement permission: `role_grants` empty, router.ex moduledoc).
- Preconditions for every outline: the procurement module installed on the tenant (today `blocked_by:
  module-not-installed-on-active-tenant`, as in BP-PROCUREMENT-02), an active department and an active unit of measure
  (inputs `department`, `unit`).
- Screens: no procurement module in `web/src/modules/registry.ts` today. Until T-3830 merges every step is an API step.
  A screen step is written only for a label found in the i18n catalogs of the new module (look it up first; none is named here).
- Cleanup: a request cannot be deleted by any route. Approved requests are closed by cancelling their line (as
  BP-PROCUREMENT-02/04); a draft or submitted request stays and is recognised by the run id in its justification (UAT
  assumption, to be confirmed by the process owner).
- Counts, numbers, versions and hashes are read at run time (`save`), never written in.

## 1. T-3832 — approval screen (BP-PROCUREMENT-16)

Scenario `BP-PROCUREMENT-16-approval-screen`, tenant `qoimeks-qa2`, actors admin (requester), admin2 (decider).
Behaviour expected from the item: the screen decides on exactly the version and hash it shows; self-decision refused
(`:self_decision`, decisions.ex:207); stale version refused; replay returns the first decision (router.ex:104-116:
201, 200 replayed, 403, 409, 422, 503).

| Step | Actor | Call / screen | Check (`says` named where `present` is used) |
|---|---|---|---|
| s1 | admin | create request (router.ex:64), save `doc` | 201, state draft, version_no 1 |
| s2 | admin | submit (router.ex:86) | 200, state submitted; save `hash`, `version` |
| s3 | admin2 | screen: open the request detail (T-3830) | version and hash shown equal the saved ones; `present` on hash with `says` "the screen shows the hash it will decide" |
| s4 | admin2 | decide `approve` with the saved version and hash, key `uat-16-${uuid}` | 201; read: state approved |
| s5 | admin2 | same call, same key | 200, replayed true, same decision (replay shows the first decision) |
| s6 | admin | request B submitted; decide with own token | refused 403 (self decision), sentence in words on screen, not "forbidden" |
| s7 | admin2 | decide request C with a wrong hash | refused 422 `binding_refused` |
| s8 | admin2 | decide request D (revised after submit, so version 1 is closed) with version 1 | refused 409 `version_closed` (BP-PROCUREMENT-02 s7 path) |
| s9 | admin2 | decide `return` on request E, then `reject` on F | 201 each; states returned and rejected |
| s10 | storekeeper | decide anything | refused 403 (no ProcurementRequestDecide) |
| s11 | anonymous | decide without credential | refused 401, same body as s10 wrong-credential case |
| s12 | admin2 | other tenant's document id on this tenant | uniform 404 (INV-5), identical to an unknown id |

Empty case: the decider opens the approval screen with no request in state submitted: the empty state renders, no error
(depends on T-3830 carrying a state filter: the input page says "approver filter needs the list route to carry a status
filter"). Maximum case: justification and line count at the content limits read from `purchase_request.ex` at write time
(not copied here); the decision on the largest valid request is still 201.
Four-eyes: s6 is the four-eyes case; a UAT walk needs two administrators (admin, admin2).
Cleanup: cancel the line of each approved request with a reason (BP-PROCUREMENT-04 path); returned/rejected ones stay.
Source of the expectations: the requirement (REQ ids of BP-PROCUREMENT-16 in `docs/bp/procurement.json`, to be read by the
writer) and decision 0091 where it speaks of retry by client id (the existing BP-PROCUREMENT-12 case).

## 2. T-3833 — officer, supplier, reference, cancel on a line (BP-PROCUREMENT-17)

Scenario `BP-PROCUREMENT-17-line-actions`, actors admin (requester and officer user), admin2 (decider), storekeeper.
Routes: router.ex:133-145 under `ProcurementLineRecord`; read `GET .../lines/:line_no` (router.ex:119).

| Step | Actor | Call | Check |
|---|---|---|---|
| s1 | admin | create and submit request with two lines | 201, 200; save `doc`, `hash` |
| s2 | admin | record officer on line 1 before approval | refused 409 `not_approved` (line_events.ex:383) |
| s3 | admin2 | approve | 201 |
| s4 | admin | officer on line 1 (`officer_id`, key) | 2xx; read line: history lists the officer event (`present` on the event time, says "the history shows when it was recorded") |
| s5 | admin | supplier (`source_system`, `identifier`, `display_name`) | 2xx; read line shows supplier |
| s6 | admin | reference (`source_system`, `identifier`, `kind`) | 2xx; read line shows reference |
| s7 | admin | same officer call, same key | replay: no second event (history length unchanged: compare with the length read in s4) |
| s8 | admin | cancel line 2 with blank reason | refused 422 `reason_required` (documents.ex:1074; confirm the atom `LineEvents.cancel_line/3` returns before writing: the input page says to read it) |
| s9 | admin | cancel line 2 with a reason of 501 characters | refused 422 `reason_too_long` (limit 500, documents.ex:1010; confirm for the line route) |
| s10 | admin | cancel line 2 with a valid reason | 2xx; request status read shows the fulfilment status |
| s11 | admin | cancel line 1 (the last open line) | 2xx; request closed or cancelled per `LineEvents.request_status` |
| s12 | admin | any line action after close | refused 409 `request_closed` (line_events.ex:283); screen: buttons off |
| s13 | storekeeper | officer, supplier, reference, cancel | each refused 403 (no ProcurementLineRecord) |
| s14 | storekeeper | read the line | uniform 404 (not the requester, no Decide or LineRecord: router.ex:119-127) |
| s15 | anonymous | officer without credential | refused 401 |

Empty case: a request with one line, cancelled with the shortest valid reason (one character after trim). Maximum case: a
reason of exactly 500 characters is accepted (its own step, not inside a refusal step). Other tenant: line of a document id
from another tenant, 404 identical to an unknown line number. Four-eyes: not a rule of the line events; none asserted.
Cleanup: cancel lines as in s10/s11; the officer, supplier and reference events cannot be undone, so the scenario says so in its description.
Tenant customization: the supplier source and cancel reasons list are not customization points today (input page, item 3833):
no step may assume a list; the free text is the current behaviour and is named as such only where no requirement asks otherwise.

## 3. T-3829 — expose `update_draft/4` (BP-PROCUREMENT-19)

Scenario `BP-PROCUREMENT-19-edit-draft`, actors admin (owner), admin2, storekeeper. New route (name to be read from the
merged router at write time; not on main today: `grep update_draft` in router.ex finds nothing, orphan listed in
`docs/bp/orphans-procurement.md:26`), under `ProcurementRequestWrite`, body as `/revise`.

Prerequisite check for the writer: the route exists on origin/main; if absent the scenario is `blocked_by` the build task.

| Step | Actor | Call | Check |
|---|---|---|---|
| s1 | admin | create draft, justification "UAT ${run_id} v1" | 201, version_no 1, state draft; save `doc` |
| s2 | admin | edit the draft: new justification, one more line, new total | 2xx; version_no still 1 (a draft edit is not a revision: confirm in `Documents.edit_draft`, which updates the open draft in place, documents.ex:409) |
| s3 | admin | read the request | the new justification and line count are shown; the old text is gone |
| s4 | admin | edit with an invalid line (quantity not a number) | refused 422, same reason as on create |
| s5 | admin | read | content unchanged by s4 (value still shown through a route that shows it) |
| s6 | admin2 | edit admin's draft | uniform 404 (owner only: `owned/3`), identical to unknown id |
| s7 | storekeeper | edit | refused 403 (no ProcurementRequestWrite) |
| s8 | anonymous | edit | refused 401 |
| s9 | admin | submit the draft, then edit again | refused; the status code and atom are READ from `Documents.edit_draft` at write time (the input page says so; `draft_of!` is called with no open draft: if it raises, that is a DEFECT of INV-8, to be opened, not documented as expected) |
| s10 | admin | edit with id of another tenant | 404, identical to unknown id |

Empty case: edit to a request with the minimum valid content (one line) is accepted. Maximum case: content at the size
limit of create is accepted, one over is refused (limits read from `purchase_request.ex`). Four-eyes: none for a draft edit.
Cleanup: the edited draft stays (cannot be deleted); recognised by the run id.

## 4. Runner gaps (what the runner cannot express today; read `scripts/uat/README.md`)

1. Screen steps: the runner drives API calls (and `gui` checks only where a module screen exists); there is no procurement
   screen until T-3830/3831/3832/3833 merge, so the screen lines of sections 1 and 2 stay API steps for now.
2. A step "same key again, expect replay and no second event" needs `expect_repeat` (README names it); the comparison of a
   history length between two reads has no `compare` form: the writer saves the length and asserts equality with `equals`
   only if `save` can hold a count: a gap to confirm.
3. The 503 on submit ("try again") cannot be provoked by a runner step: not expressible, no probe of a write endpoint.
4. A second administrator (admin2) is a roster assumption; no step may rely on it before the account is confirmed.
5. Catalogue/route registration: the new ids BP-PROCUREMENT-16/17/19 and files must be listed in `rc-bp-procurement.json`
   (and any SEC id in `rc-sec-procurement.json`); check the next free id with `git fetch` and `git branch -r` at write time.

## 5. Header lines for the future scenario group (R8)

1. Scope: `qoimeks-qa2` exists. 2. Actors: admin, admin2 (UAT assumption), storekeeper. 3. Host and screens: API only until
T-3830 merges. 4. Data: department, unit, procurement module installed (blocked_by). 5. Executable: HTTP steps, gaps in section 4.
6. Dry run: not run (D-194). EXPECTATION CORRECTIONS: 0 (outline only; atoms marked "confirm" are read at write time).
