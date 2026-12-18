# UAT scenario review: sharpened items of the area assets (T-4021, 4 Dec 2026)

Docs only (D-194): nothing was run on QA, no scenario file was edited. Input: `docs/bp/backlog-sharpened-assets.md`
(T-3925). Read in this tree after merging origin/main; every file named below was listed with `ls`/`git log` here.
Standing rule D-251/D-252: core as in the books, tenant customization preferred; the sources (IAS 16, ISO 55001,
Инв-8, segregation of duties) keep the UNVERIFIED clause marks of the input page; no clause number is added here.

## Which items are READY

| Note | Item | Verdict on the input page | Used here |
|---|---|---|---|
| T-3782, T-3760, T-3761, T-3783, T-3762 | A1-A4, A7 | NEEDS A CHANGE OF THE ROW (delivered, close) | no outline |
| T-3784 | A5: BP-ASSETS-06, 09 | READY (08 = NEEDS A CHANGE OF THE ROW) | outlines 1, 2 |
| T-3785 | A6: BP-ASSETS-11a | READY for the part before opening (11b/12 = skeleton) | outline 3 |

**Finding that changes the work:** the files the READY notes ask to create are already on main:
`test/uat/processes/BP-ASSETS-06-write-off.json` (9a, #5402), `-09-reverse.json`, `-08-opening-second-approver.json`
(same commit 9652d15c6) and `-11-12-asset-count-decisions-signing.json` (51a194c1b, #5389). So the outlines below are
the ACCEPTANCE the existing files are to be held to (a review checklist), not new files. The BUILD tasks T-3784 and
T-3785 should be re-read as "verify and close", not "write". Roster: `actors.yaml` names `qoimeks-qa2-admin`,
`-admin2`, `-storekeeper` (the files' `dry_run.actors` use the first and last, 08 also admin2).

## Outline 1: BP-ASSETS-06 write-off (acceptance)

Actors: admin (TENANT_ADMIN) for the whole walk; storekeeper only for the refusal. Tenant: `qoimeks-qa2`.
Preconditions (read, never written): one active place/org-unit link, one active employee (steps g1, g2, `entity_type`
`location_org_unit_link`, `org_employee`); assets installed, definitions ACTIVE; the balance count of the new card is
read at the start and compared at the end (never an absolute number).

| Step | Actor | Does | Checked after (says + expect) |
|---|---|---|---|
| s1-s4 | admin | register a throwaway card, commission it, issue, claim and complete the post task (`wait_task for_document`, step `post`) | 201, 201, 200; card on hand |
| s5 | admin | read the movements of the commission | `exists` on the first row: the positive entry |
| s6 | admin | write-off with a `reason_code` outside `disposed lost broken expired other` | refused 422, nothing created |
| s7 | admin | write-off with an event time over 96 h old (and, as a second step, over 300 s in the future) | refused 422 each; one refusal per step (never "then") |
| s8-s10 | admin | write-off with a valid reason, issue, claim and complete the post task | 201, 200, 200 |
| s11 | admin | read the document | state posted, reason kept |
| s12 | admin | read the movements | a negative entry for the card; balance = start count minus this walk's quantity |
| cleanup | admin | reverse what the walk posted (outline 2 path), retire the card | balance equals the start value |

Refusal and edge cases to hold: (a) wrong reason (422); (b) retired card answers `card_not_active`
(`documents/checks.ex`, read the order of the checks before naming the reason); (c) no credential, or a wrong token:
401, identical body each time, nothing changed (one unauthorized step per group, the BA rule); (d) other tenant: the
document id of the first tenant read with the token of another tenant answers 404 (covered by
`SEC-ASSETS-05-real-card-document-cross-tenant.json`; do not duplicate, reference it); (e) four-eyes is NOT a rule of
write-off (it is of the opening): do not write a four-eyes step here; (f) empty case: a write-off with no lines is
refused 422; maximum case: quantity above the balance is refused (read the check in `assets/documents/checks.ex`
before fixing the reason text; if the code accepts it, that is a DEFECT against the double-entry rule, open a defect
task, do not write "current behaviour" as expected).
Customization to name in the header: who holds the post task (the tenant role label), the approval rule of the
`assets_*` definitions. The reason list is in code (`documents/shape.ex`): a tenant that needs another reason has
no switch today; flagged for the owner on the input page, NOT blocking.

## Outline 2: BP-ASSETS-09 reverse (acceptance)

Actors: admin (reverses), storekeeper (refused). Setup g1-g2, s1-s4 as in outline 1 (throwaway card commissioned and
posted through My Tasks).

| Step | Actor | Does | Checked after |
|---|---|---|---|
| s5 | storekeeper | `reverse` on the posted document | 403 (the permission to reverse is never grantable); `says` names that the document stays posted |
| s6 | admin | read the document | still posted (proof the refusal changed nothing) |
| s7 | admin | `reverse` with a reason | 200, STARTS the reversal task only |
| s8 | admin | `wait_task` step `reverse`, claim, complete | 200; the second administrator is not needed (no four-eyes on reversal) |
| s9 | admin | read the document | reversed; the placement is back (movements show the negating entry) |
| s10 | admin | `reverse` the same document again | 409 (`document_reversed`, `posting.ex` per the input page) |
| extra | admin | reverse a draft that was never posted | refused 409 `document_not_posted` (`posting.ex`), one step, own `says` |

Edge cases: no credential on `reverse`: 401 and the document unchanged; other tenant: 404 (SEC-ASSETS-05). Cleanup:
retire the card; one inactive card named with `${run_id}` stays as history (stated in the description, as the file
does). A receipt cannot be withdrawn (409 `posting_pending`); a pending post task of a commission or write-off can
(`Kinds.withdrawable?`): cleanup uses this only for a walk that stopped before the post task was done.

## Outline 3: BP-ASSETS-11a count order, before opening (acceptance)

Actors: admin issues; storekeeper refused. Precondition: setting `count_enabled` ON on the QA tenant (UAT assumption,
to be confirmed by the process owner; not probed by a write; say in the result whether it was seen deployed).
Fixture: `test/uat/fixtures/asset_open_count.json` (an ISSUED order, state `ordered`, cancelled by cleanup).

| Step | Actor | Does | Checked after |
|---|---|---|---|
| s1 | admin | read the count by `${asset_count_id}` | 200, state `ordered`; the fields read at run time |
| s2 | storekeeper | `cancel` the order | refused (not the chair; reason `not_chair`, assert the reason, not only the status) |
| s3 | admin | `open` outside the planned window | refused (`count_state_invalid` or the window rule; read the order of rules in `counts` handler first) |
| s4-s6 | admin | read the result, enter a line, `sign` before close | each refused `count_state_invalid` (a decision before close) |
| s7 | none | read the count without a credential | 401, identical body, nothing changed |
| s8 | admin | read the count again | still `ordered`, unchanged |
| cleanup | admin | cancel the unopened order (chair) | count reads cancelled; no residue |

Edge cases: `count_enabled` OFF answers the 404 of a tenant without the module on every count route (needs a tenant
or a setting undo the runner can do; today only a re-run-tolerant read: see gap R3); overlapping scope refused
`count_scope_overlaps` (a second order over the same places while the first exists: one create, one refusal);
empty case: an order with no places in scope refused 422; maximum case: scope larger than the freeze limit
(`count_freeze_limit_minutes`) is read from the setting, never hard-coded.
Signer: the signer is NOT the administrator (`lib/letflow/modules/assets/count_signer.ex`, no bypass, deliberate and core); the tenant
customizes it with `count_signer_role` (default `accountant`). Do not give admin that role to make a step pass.

## Skeletons (not READY: keep `blocked_by`, counted BLOCKED, never red)

- 11b/12 (open, enter found/missing, close, sheet signatures, decide, sign, draft documents, `signed`): needs a runner
  now-plus-hours value (R1) and a roster actor holding `count_signer_role` on `qoimeks-qa2` (E1). Refusals to
  assert once unblocked: `signer_role_not_configured`, `signer_role_not_held` for admin and for storekeeper, decision
  before close. The existing file's steps w1-w4 carry the marker; do not lift it here.
- 08 opening with a second approver: the walk is on main, but the row's premise (a hand-built opening) is refused
  `org_unit_mismatch` (`opening_checks.ex`) for cards made by `POST /cards`; the proof needs an xlsx import
  step (R2). Acceptance when unblocked: the administrator who issued cannot complete the approve task (403,
  `distinct_from: ["submit"]`, `pack.json`); `admin2` can; balance read afterwards. The file already asserts the
  refusal (s16 403) and the second approver (s19): check s13-s14 against the org-unit rule before it is called green.

## Runner gaps (what the runner cannot express today)

| Id | Gap | Evidence | Effect |
|---|---|---|---|
| R1 | no "now plus hours" built-in (`${now_utc}` only); an order cannot be opened inside its planned window | `scripts/uat/README.md`, list of built-ins near line 95 | 11b/12 blocked |
| R2 | no file upload body (xlsx) step | input page A5 pitfall (i); `test/uat/processes/planned/assets-scenarios-index.md` | 08 cannot be driven end to end |
| R3 | no step that flips a tenant setting (`count_enabled`) and undoes it | input page A6 pitfall (iii) | the 404-when-off case stays a precondition note |
| R4 | no per-step Authorization of a SECOND tenant inside one tenant's walk | walk uses the dedicated SEC files | cross-tenant case is a reference, not a step |

Environment gaps: E1 no roster actor with `count_signer_role` on `qoimeks-qa2` (request the role row and the login;
BLOCKED-by-environment). E2 `admin2` login must exist (UAT assumption, to be confirmed by the process owner).

## Check list before each file is called done (for the build tasks)

1. Every step that uses `present` has a `says` that names why the key may be null or empty (README `present`).
2. Every refusal step asserts the reason or the unchanged state, one request per step.
3. Cleanup restores the start state; the balance is compared with the count read at the start.
4. Chains: 06, 09, 11 in `test/uat/chains/rc-bp-assets.json`; the SEC refusal in `rc-sec-assets.json` (verify with
   `python3 scripts/uat/check_catalog.py` before merging, and again after the last merge of main).
5. No `$.items[N]` assertion on a server-owned list; use `[?name=...]` or a `positional_ok` with a reason.
6. Dry run: `python3 -B scripts/uat/runner.py dry-run --files <files>` on the final tree, by the build task, not here.
