# Assets area: runner scenarios designed for the processes that have none (T-3697, 2 Dec 2026)

DESIGN ONLY. Nothing here was run on QA (D-194). The files are `*.draft.txt` on purpose: the extension keeps them out
of `test/uat/processes/*.json` (dry-run selection, check_catalog "process file in no chain"). Source of the list:
`docs/bp/assets.md` "Gaps of the area": 14 processes without a scenario (BP-ASSETS-01..13, 16).

The assets module IS installed on `qoimeks-qa2`: commit 5b1c7b32f (PR #4995, 21 Nov 2026) removed the `blocked_by` marker from
SEC-ASSETS-01..04 ("assets module installed by infra"), so the drafts carry no marker. (The README line at scripts/uat/README.md
"A file whose dry_run block has blocked_by" still names that marker as an example; it is stale and is not cited here.) What is
merged: the code (routes in `lib/letflow/modules/assets/router.ex`) and the route tests in `test/letflow/modules/assets/`.
Each draft reads the org unit, the location and two employees from the tenant in its first steps (entity query, nothing is
written) and passes `check_processes.py --strict` with 0 problems (checked on a `.json` copy of each file).

## Table

| Process | Draft file | Playable by the runner | Status |
|---|---|---|---|
| BP-ASSETS-01 card register/correct/retire | BP-ASSETS-01-card-register-correct-retire | yes (API) | READY (design) |
| BP-ASSETS-02 card photos | BP-ASSETS-02-card-photos | card and refusals yes; photo upload NO | WAITING FOR a small PNG under test/uat/fixtures (task to queue) |
| BP-ASSETS-03 commission | BP-ASSETS-03-commission-asset | yes, with My Tasks steps | READY (design) |
| BP-ASSETS-04 change responsible | BP-ASSETS-04-change-responsible | yes | READY (design) |
| BP-ASSETS-05 hand over | BP-ASSETS-05-hand-over | yes (needs a second org unit, input) | READY (design) |
| BP-ASSETS-06 write off | BP-ASSETS-06-write-off | yes | READY (design) |
| BP-ASSETS-07 kind change | BP-ASSETS-07-kind-change (stub) | not yet (needs stock leg) | LEFT FOR A SECOND TASK |
| BP-ASSETS-08 opening | BP-ASSETS-08-opening | no, until the import step exists | BLOCKED-by-environment until the import step with a fixture file exists (card route cannot carry the org unit, opening_checks.ex:103,151) |
| BP-ASSETS-09 reversal | BP-ASSETS-09-reversal-refusals (+ real reversal inside 03..06, 08) | yes | READY (design) |
| BP-ASSETS-10 drafts | BP-ASSETS-10-draft-find-correct-discard | yes | READY (design) |
| BP-ASSETS-11/12 count | BP-ASSETS-11-12-asset-count-decisions-signing (process file, blocked_by) + planned/BP-ASSETS-12-signing.draft.txt | order/sheet yes; signing needs the signer role | WAITING FOR count_enabled and a roster accountant |
| BP-ASSETS-13 reports | BP-ASSETS-13-register-reports | yes (read only) | READY (design) |
| BP-ASSETS-16 photo types/limits | not drafted | NO (upload) | LEFT FOR A SECOND TASK with BP-ASSETS-02 |

## What each draft does and where it is grounded

- Bodies: card `{inventory_number, name, kind: "fixed", idempotency_key}` from `cards_router_test.exs` (`body/3`, lines ~106-125);
  document bodies per kind from `kinds.ex` (header_keys/required, line_keys): commission has material_responsible_id and actual_user_id; change has from_/to_ pairs; handover adds to_org_unit_id; writeoff needs reason_code (disposed, lost, broken, expired, other; shape.ex:41); opening has only org_unit_id and note in the header and puts location/responsible on the line. event_time is `${now_utc}`; the document answer key is `state` (draft, posted, reversed); a reverse body is `{"reason_code": "wrong_document"}` (posting.ex:60). Document kinds are `commission, change, handover, writeoff, kind_change, opening`
  (`lib/letflow/modules/assets/documents/kinds.ex` lines 28, 45, 64, 83, 100, 116).
- Permissions (assets.ex:24, 164, 311-314, router.ex:316, 387, 447): reverse, reconcile, count order and card write are
  administrator-only; the storekeeper is refused 403. Posting and reversal tasks are completed by the administrator in My Tasks
  (`wait_task` with `for_document`, step `post` or `reverse`; README line 152). Issuing only starts the task.
- Precondition of every storekeeper step that expects 200 (document create, issue, balances, movements): the storekeeper holds AssetsRead and AssetsPost through the per-tenant overlay `storekeeper_grants` seeded at install (assets.ex:157-163, 543; authorization.ex:2117). Without it those steps answer 403. The photo delete is refused to the storekeeper (403 photos_delete_required, card_photos.ex:228-230): the storekeeper holds neither PhotosAdd nor PhotosDelete.
- BP-ASSETS-08 is WAITING FOR an import step: a card made through POST /cards has no org unit and the opening's issue refuses it (org_unit_mismatch, opening_checks.ex:103,151). The issue call completes the opening's submit task itself (posting.ex:180); only the approve task is a My Tasks step.
- BP-ASSETS-11/12 expects [200, 404] on GET /counts: 404 means count_enabled is off (assets.ex:115-117), BLOCKED-by-environment.
- Refusal cases per draft: storekeeper refused (403) on administrator functions, no credential (401), unknown id (404),
  wrong state (draft reversed). Another tenant: already proven by SEC-ASSETS-02 (BP-ASSETS-14), not repeated.
- Cleanup: every draft that posts reverses its own documents (opposite order) and retires its card; a retired card stays as
  history (no delete route), so assertions filter by the run id, never by the tenant.
- Not asserted: absolute document numbers, balances, counts of other sessions.

## Open points the first real run must settle (marked `note` inside the steps)

1. The input ids (org unit, location, two employees, a second org unit for hand-over) are read by the first steps (entity query); the org unit and the location come from ONE active `location_org_unit_link` row (the issue step refuses `not_linked` unless the location is linked to the org unit); BP-ASSETS-05 needs one location linked to TWO active org units (the handover checks the place of both sides), else its g2 step is BLOCKED-by-environment; the tenant needs at least two employees. Card bodies carry no event_time and no lines (the card route refuses them) and the card id is read from record_id. BP-ASSETS-10 finds the draft by its id; BP-ASSETS-13 does not assert the reconcile mismatch list (shape on QA unverified).
2. Exact statuses of: reversal of a draft (409 vs 422), photo delete by a non-admin, storekeeper on `/counts` (guard AssetsCountOrder, no role grant: 403 expected) and the list filter name of `GET /documents`.
3. `PUT /documents/:id` body: the drafts send the full document (replace semantics, documents_router_test.exs ~85-91).
4. Four-eyes on the post step and the opening approval need a second administrator: UAT assumption, to be confirmed by the process owner.
5. The `step` names of the opening (`submit`, `approve`) are read from the seeded definition before the run.

## Manual walks (cannot be played by the runner)

- BP-ASSETS-02 photos and BP-ASSETS-16 limits (real image file, browser upload): on the card screen the administrator adds a small
  PNG, sees it in the gallery, sets a caption and main photo, reorders, deletes; then tries a text file renamed `.png` and a file over
  the size limit: the screen shows the refusal (photo_type_not_allowed / photo_too_large, 422) and the gallery is unchanged;
  the storekeeper cannot delete a photo he did not add. Needs a person with a browser and two small test files.
- BP-ASSETS-11/12 signing: the signer role holder (accountant) signs the sheet and decides each result line in the browser;
  a real person with that role is required (none in the roster).
- Printing (ДА-1..ДА-4, Инв-8): the forms are read by a person (layout, language ru/kk); the runner can only check 200 and a non-empty body.

## Left for a second task

BP-ASSETS-08 (an xlsx import step with a fixture file, so the card carries the opening's org unit), BP-ASSETS-07 (kind change, needs the stock receipt leg and the catalog), BP-ASSETS-16 and the photo steps of BP-ASSETS-02 (a small PNG must be committed under test/uat/fixtures; the upload step takes a relative name there, README), and the full request bodies of the count (BP-ASSETS-11/12) once `count_enabled`
is on. Also a roster accountant request for the signer.
