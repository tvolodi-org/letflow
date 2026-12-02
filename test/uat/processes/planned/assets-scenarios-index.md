# Assets area: runner scenarios designed for the processes that have none (T-3697, 2 Dec 2026)

DESIGN ONLY. Nothing here was run on QA (D-194). The files are `*.draft.txt` on purpose: the extension keeps them out
of `test/uat/processes/*.json` (dry-run selection, check_catalog "process file in no chain"). Source of the list:
`docs/bp/assets.md` "Gaps of the area": 14 processes without a scenario (BP-ASSETS-01..13, 16).

Every draft carries `dry_run.blocked_by: assets-module-on-active-tenant` (the marker of SEC-ASSETS-01..04, scripts/uat/README.md
"A file whose dry_run block has blocked_by"). They are all **WAITING FOR** that infra task: the assets module installed on
`qoimeks-qa2`. Nothing is READY yet; what is merged is the code (routes in `lib/letflow/modules/assets/router.ex`, the
route tests in `test/letflow/modules/assets/`).

## Table

| Process | Draft file | Playable by the runner | Status |
|---|---|---|---|
| BP-ASSETS-01 card register/correct/retire | BP-ASSETS-01-card-register-correct-retire | yes (API) | WAITING FOR assets-module-on-active-tenant |
| BP-ASSETS-02 card photos | BP-ASSETS-02-card-photos | card and refusals yes; photo upload NO | WAITING FOR a runner photo fixture (task to queue) |
| BP-ASSETS-03 commission | BP-ASSETS-03-commission-asset | yes, with My Tasks steps | WAITING FOR the module marker |
| BP-ASSETS-04 change responsible | BP-ASSETS-04-change-responsible | yes | WAITING FOR the module marker |
| BP-ASSETS-05 hand over | BP-ASSETS-05-hand-over | yes (needs a second org unit, input) | WAITING FOR the module marker |
| BP-ASSETS-06 write off | BP-ASSETS-06-write-off | yes | WAITING FOR the module marker |
| BP-ASSETS-07 kind change | BP-ASSETS-07-kind-change (stub) | not yet (needs stock leg) | LEFT FOR A SECOND TASK |
| BP-ASSETS-08 opening | BP-ASSETS-08-opening | yes if a second approver exists | WAITING FOR the module marker and the approval-rule read |
| BP-ASSETS-09 reversal | BP-ASSETS-09-reversal-refusals (+ real reversal inside 03..06, 08) | yes | WAITING FOR the module marker |
| BP-ASSETS-10 drafts | BP-ASSETS-10-draft-find-correct-discard | yes | WAITING FOR the module marker |
| BP-ASSETS-11/12 count | BP-ASSETS-11-12-count-and-decisions (skeleton: gate steps and refusals) | order/sheet yes; signing needs the signer role | WAITING FOR count_enabled and a roster accountant |
| BP-ASSETS-13 reports | BP-ASSETS-13-register-reports | yes (read only) | WAITING FOR the module marker |
| BP-ASSETS-16 photo types/limits | not drafted | NO (upload) | LEFT FOR A SECOND TASK with BP-ASSETS-02 |

## What each draft does and where it is grounded

- Bodies: card `{inventory_number, name, kind: "fixed", idempotency_key}` from `cards_router_test.exs` (`body/3`, lines ~106-125);
  document `{kind, org_unit_id, location_id, material_responsible_id, actual_user_id, event_time, note, lines[{asset_id, quantity}]}`
  from `documents_fixture.exs` `body/2` (line 141). Document kinds are `commission, change, handover, writeoff, kind_change, opening`
  (`lib/letflow/modules/assets/documents/kinds.ex` lines 28, 45, 64, 83, 100, 116).
- Permissions (assets.ex:24, 164, 311-314, router.ex:316, 387, 447): reverse, reconcile, count order and card write are
  administrator-only; the storekeeper is refused 403. Posting and reversal tasks are completed by the administrator in My Tasks
  (`wait_task` with `for_document`, step `post` or `reverse`; README line 152). Issuing only starts the task.
- Refusal cases per draft: storekeeper refused (403) on administrator functions, no credential (401), unknown id (404),
  wrong state (draft reversed). Another tenant: already proven by SEC-ASSETS-02 (BP-ASSETS-14), not repeated.
- Cleanup: every draft that posts reverses its own documents (opposite order) and retires its card; a retired card stays as
  history (no delete route), so assertions filter by the run id, never by the tenant.
- Not asserted: absolute document numbers, balances, counts of other sessions.

## Open points the first real run must settle (marked `note` inside the steps)

1. The input ids (org unit, location, two employees, a second unit for hand-over) are read at the start from the tenant: no value is hard-coded.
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

BP-ASSETS-07 (kind change, needs the stock receipt leg and the catalog), BP-ASSETS-16 and the photo steps of BP-ASSETS-02 (runner
needs an image fixture in the generated set), and the full request bodies of the count (BP-ASSETS-11/12) once `count_enabled`
is on. Also a roster accountant request for the signer.
