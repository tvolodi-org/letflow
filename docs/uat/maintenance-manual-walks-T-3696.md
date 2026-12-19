# Maintenance manual walks — T-3696

DESIGN ONLY / NOT RUN. Each numbered section below is one independent manual
scenario for the named map process. It is not a JSON runner script or a PASS.
Source revision, roster, setup/reset prerequisites and the gap inventory are in
`docs/uat/maintenance-scenario-design-T-3696.md`. These seven map processes still
have no runner scenario. The intended result is business behaviour, not a
particular translated label or a fixed total.

Scope: qoimeks-qa2 for CMMS; sss-rehearsal2 for foreign-company refusals.
Actors: only the roster's home administrator, home storekeeper and foreign
administrator are available here; the TASK_WORKER-only phone actor is missing.
Host and screens: routes/components read on the stated revision; no host or
live screen checked.
Data: synthetic asset card with org unit, isolated reset and live access must
be supplied first. Record identifiers and counts at the start, never from prose.
Executable: browser or approved HTTP-client operations below; missing-actor
and missing-credential scenarios stop at preconditions, not at a failed step.
Dry run: NOT RUN by PM instruction; no QA preflight or write probe.

## BP-MAINTENANCE-09 — Report and review a fault on the web

READY: merged request form, list/detail, photo upload and rejection components.
WAITING FOR the unqueued environment/reset task named in the design note.
The JSON runner has no module-browser interaction kind; an acceptance runner
may write a browser script. This is not blocked by a missing pipeline_test.

Actors: home administrator; home storekeeper for refusal; foreign administrator
for isolation. Preconditions: sign-ins and installed module proven for both
tenants; active synthetic equipment with an organisation unit; a resettable
environment; the committed synthetic PNG available as the upload file. Record
the equipment's inventory number/name and all created request identifiers during
this walk. Do not use the request created by an unrelated concurrent session.

1. As the administrator, open the selected equipment card and choose the action
   to report a problem. Confirm that the equipment is already selected on the
   new-report form and matches the card read at the start.
2. Attempt to submit a report with no description. Expect a validation error
   and no newly created request from this submission.
3. Enter a short fault description carrying the run marker, choose an offered
   urgency, and select the synthetic picture. Submit once. Expect the request
   detail to open; record its number and identity, and compare the equipment,
   description and urgency with what was entered.
4. Open the picture. Expect a viewable synthetic picture, not an error or another
   request's image. Record the picture identity. With the HTTP client, inspect
   its stored media type and private caching and content-sniffing protection;
   compare the decoded pixels with the supplied fixture rather than assuming
   uploaded bytes survive metadata processing unchanged.
5. Return to the request list, use its status control to show new requests and
   locate this run's recorded request. Open it; expect the same details.
6. Attempt to reject it without a reason. Expect a required-reason validation
   error and the request still awaiting review. Then enter a run-marked reason
   and confirm rejection. Expect the recorded reason and rejected state.
7. As the storekeeper, try to open the same request screen and to submit a fault
   report with the HTTP client. Expect permission refusal, no disclosed request
   details and no request created by that attempt. As the foreign administrator,
   try to read the recorded request and picture: expect the unknown-record
   refusal, with identical stable error fields to a genuinely unknown record
   after removing the per-call trace field.
8. As the home administrator, reread this request and its picture. Expect the
   same rejected request, reason and picture, unchanged by the refused actions.

Cleanup: reject this walk's request if it is still new; do not alter another
request. The picture, issued number and rejected record remain. Restore the
isolated starting fixture and compare the starting counts. Without that reset,
the walk is BLOCKED before creation, not cleanly finished.

Sources: REQ-898 and REQ-894/895; `web/src/modules/maintenance/maintenanceRoutes.tsx::admin/maintenance`,
`web/src/modules/maintenance/MaintenanceRequestFormPage.tsx`, `web/src/modules/maintenance/MaintenanceRequestsPage.tsx`,
`MaintenancePhotoImage.tsx`; `web/src/modules/assets/cardActions.ts`;
`lib/letflow/modules/maintenance/photos.ex`. The catalog is
`web/src/modules/maintenance/maintenanceMessages.ts`. Assertions do not
invent quoted button text or a nonexistent list search control.

## BP-MAINTENANCE-10 — Make, assign and finish an order on the web

READY: merged order form/list/detail and own-work page. WAITING FOR the unqueued
environment/reset task. Missing TASK_WORKER-only coverage is kept separate;
this walk uses the existing administrator as the named assignee, a supported
slice-1 user, and does not claim a least-role completion proof.

Actors: home administrator as planner and addressed person; home storekeeper
and foreign administrator for refusal. Preconditions: the common isolated
fixture and a newly reported synthetic fault for this walk. The fixture setup
records its request identity, description, urgency and equipment at run time.
No four-eyes policy is invented; slice 1 does not require one.

1. As the administrator, open this run's request and choose the action to make
   a work order. Expect the request's equipment, description and urgency to be
   shown without editing; choose the administrator from the active-user picker
   and submit. Record the new order's identity and number.
2. Reopen the source request. Expect an ordered state and a link to exactly the
   recorded order. Following it shows the same equipment and description.
3. Open the order list. Filter by its available equipment and status controls;
   locate the recorded order by its number, paging if needed. Do not assume a
   search box or a fixed row position. Expect the selected person's assignment.
4. Open the assignment control and choose the same active administrator again.
   Expect the order and pending task still addressed to that person, without
   creating another order. Do not assert an email count from a screen action.
5. Open the signed-in person's maintenance-work list. Find this order by the
   recorded number and equipment, open its task, and check the description.
   In My Tasks take the task, enter run-marked work performed and complete it.
   Expect the task to leave the pending-work list after refresh. The order
   detail shows work reported, that person and a completion time.
6. In My Tasks locate this order's close task, take it and complete it. Expect
   the order to be closed, with the work text/person/time and number retained.
7. As the storekeeper, try to open the administrative order view and to assign
   the order with an HTTP client. Expect permission refusal. As the foreign
   administrator, try to read and reassign its recorded identity; expect the
   same unknown-record answer as for an unknown identity, ignoring trace fields.
8. As the home administrator, attempt reassignment of the closed order with
   the HTTP client. Expect refusal because work is already terminal. Reread
   the order; its work and closure record is unchanged.

Cleanup: cancel only this walk's unfinished process if interrupted; a completed
process refuses cancellation as terminal. The closed or cancelled order and
ordered request are retained history, not deleted. Restore the isolated fixture.

Sources: REQ-899 and REQ-896/897; `web/src/modules/maintenance/maintenanceRoutes.tsx::requests/:id -> MaintenanceRequestsPage`,
`web/src/modules/maintenance/MaintenanceOrderFormPage.tsx`,
`web/src/modules/maintenance/MaintenanceOrdersPage.tsx`, `web/src/modules/maintenance/MaintenanceAssigneeSelect.tsx`,
`web/src/modules/maintenance/MyMaintenanceOrdersPage.tsx`; `priv/modules/maintenance/pack.json::maintenance_work_order/maintenance_work`;
`lib/letflow/modules/maintenance/orders.ex`;
`web/src/modules/maintenance/maintenanceMessages.ts` contains the controls'
labels. These are file references relative to the same module folder where
the full path is omitted; none is a claimed live screenshot.

## BP-MAINTENANCE-11 — Assigned work on phone and PWA

READY: merged mobile list, instance reads and generic task-screen navigation.
BLOCKED / WAITING FOR the unqueued TASK_WORKER-only roster/provisioning task,
the isolated environment/reset task, and an installed phone app/PWA on a real
device or acceptance browser. There is no such technician login in the home
roster; do not invent its name, give the storekeeper a role, or perform steps
for an absent actor. The following is the manual protocol **after** that task
supplies an actual roster entry and verified login.

Preconditions: the fixture gives that actor pending work for synthetic equipment,
records each order's identity, number and urgency from its creation response,
and supplies a second order addressed to another real roster user. Identify
the task for each order by that order's process. A lost-instance-read case or
page-limit case needs a separate prepared fixture; neither is assumed here.

1. Sign in as the newly rostered addressed person on the phone. Open the
   maintenance-work list. Compare the displayed order number, equipment,
   description and urgency with the prepared run data; the other person's
   task must not appear. Compare urgent-before-normal ordering only among
   the prepared rows that are actually present.
2. Open this person's recorded order. Expect the generic task form for the
   same task. Take it, enter the run's work performed and complete it. Return
   to the list and refresh; the completed work is absent from pending work.
3. As the roster administrator, read that order. Expect work reported with the
   addressed person's identity and a time; then take and complete its close
   task in My Tasks.
4. As a different roster user, attempt to complete the first person's still
   pending task in a separately prepared refusal fixture. Expect refusal and
   no work recorded. As the foreign administrator, try to read its task and
   complete it: expect the unknown-task refusal, identical in stable fields
   to an unknown task. The home administrator confirms nothing changed.
5. Restore the fixture and repeat the same behaviour in the PWA. Do not infer
   phone success from PWA success or from an API-only walk. Do not assert
   offline submission: this slice is online only.

Cleanup: the administrator cancels each unfinished process belonging to this
walk, then restores the isolated starting fixture, including the refusal
fixture. Do not take a task from the shared tenant's newest pending row.

Sources: REQ-900; `apps/mobile/lib/features/maintenance/work_orders_screen.dart`,
; `apps/mobile/lib/features/maintenance/work_orders_controller.dart`,
`apps/mobile/lib/features/maintenance/maintenance_routes.dart`; `apps/mobile/test/features/maintenance/work_orders_test.dart`.
The generic task form is `apps/mobile/lib/renderers/task/task.dart`; mobile
translations are resolved by `apps/mobile/lib/i18n/i18n.dart`. No exact label
or successful device interaction is asserted without acceptance evidence.

## BP-MAINTENANCE-12 — Read the platform's problem-report export

READY source; WAITING FOR an authorised export-credential custodian and a
read-only prepared platform-report fixture. This is the platform handoff
service, not an equipment-maintenance workflow and not a tenant administrator
permission. No credential value or invented account is supplied here.

1. The authorised custodian opens the prepared export using its dedicated
   credential held only in the approved client. Record the starting cursor
   and the prepared reports that are old enough for export. Expect only
   eligible reports after that cursor and a continuation cursor.
2. Read the next page with the returned cursor. Compare identities with the
   first page and the prepared fixture; no report is duplicated by paging.
   Read the error-group export and compare the prepared group. Expect a
   count of affected companies, never company identifiers or email addresses.
3. Read without a credential, with an invalid credential and with the existing
   foreign tenant administrator's sign-in. Each is refused identically and
   reveals no report. Read again with the dedicated export credential and
   verify the prepared reports are unchanged.

Cleanup: read-only; no report or settings are changed. Refuse to proceed if
the prepared fixture or credential custodian is unavailable. Runner automation
is deferred: its static path gate currently expects API/admin mounts, not this
separate mount. The custodian identity must come from authorised provisioning,
not from a guessed roster role.

Sources: `lib/letflow/routers/maintenance_v1.ex::GET /maintenance/v1/problem-reports`;
`lib/letflow/plugs/report_export_auth.ex`;
`test/letflow/maintenance_v1_test.exs`; `docs/runbooks/problem-report-handoff.md`.

## BP-MAINTENANCE-13 — Import an owner-review list

READY source; WAITING FOR the authorised owner-list credential custodian,
an exact reviewed synthetic export and an isolated platform fixture/reset.
This is not a tenant CMMS order and is not authorised by a tenant sign-in.
The scenario is BLOCKED before writes until those inputs are attached; it
does not prescribe an invented owner item or id.

1. Record the supplied synthetic export's item identities and the starting
   platform fixture. Import that exact approved file with the owner-list
   credential. Expect each new identity in the imported result and no
   unexpected source item; review the imported text and any supplied images
   against the file through the existing review interface.
2. Import the identical file again. Expect the same identities to be skipped,
   with no duplicate review items.
3. In independent requests, attempt that same import without credentials, with
   the export-only credential, and with the foreign tenant administrator's
   sign-in. Expect the same refusal, no imported identities and no changed
   review items. Verify through the authorised review read.

Cleanup: restore the isolated platform starting fixture; the ordinary import
has no delete/undo contract. Never use an import to test reachability, and do
not run on the shared platform tenant. Automation and the exact input fixture
belong to the second task once its prerequisites are available.

Sources: `lib/letflow/routers/maintenance_owner_list_v1.ex`;
`lib/letflow/plugs/report_export_auth.ex`;
`test/letflow/routers/maintenance_owner_list_v1_test.exs`;
`test/support/owner_list_fixture.ex` defines the synthetic source format.

## BP-MAINTENANCE-20 — Keep the two platform credentials separate

READY source; WAITING FOR the two authorised credential custodians and the
same isolated fixture and exact input file as the preceding protocol.
No tenant role is treated as either credential.

1. Independently try the read-only export with no credential, an invalid
   credential, the owner-list credential and the foreign administrator's
   sign-in. Expect identical authentication refusals and no report contents.
2. Independently try importing the reviewed file without a credential, with
   an invalid credential, with the export credential and with the foreign
   administrator's sign-in. Expect identical refusals and no imported items.
3. Read with the export credential; expect the prepared read-only response.
   Import with the owner-list credential only in the isolated fixture; expect
   the prepared import response. Verify the known reports/items through the
   corresponding authorised read, then restore the fixture.

Cleanup: no settings are changed and no tokens are logged. Restore the
isolated fixture if the positive import ran. An unset credential hash belongs
to a separately configured test environment, not a live toggle in this walk.

Sources: `lib/letflow/plugs/report_export_auth.ex`;
`lib/letflow/routers/maintenance_owner_list_v1.ex`;
`test/letflow/maintenance_v1_test.exs` and
`test/letflow/routers/maintenance_owner_list_v1_test.exs`.

## BP-MAINTENANCE-21 — Review absent inputs rather than inventing a flow

WAITING FOR the unmatched-route test/tooling task already called out by this
map entry; no task id is supplied. There is no voice input, sensor, provider
webhook or old-address maintenance feature to exercise in this slice.

1. During acceptance preparation, review the installed build's maintenance
   route inventory and the request/order screens against the mapped routes.
   Record whether a new input has actually been added; an added input needs
   its own authorised scenario and fixture before testing.
2. While none is present, record voice, inbound webhook and old-address
   interaction as not applicable, not as passed hardware/provider tests.
   Do not send speculative writes to an unlisted address.

The eventual unmatched-route refusal walk must use the real routed contract
and both an authorised home actor and foreign actor, compare unknown-path
answers and verify unchanged state. This is a follow-up specification, not
an executable assertion in this PR. No endpoint is invented to obtain 404.

Sources: `lib/letflow/modules/maintenance/router.ex`– (complete route
table and ordinary unmatched clause), `docs/bp/maintenance.json` entry
BP-MAINTENANCE-21. Search: `rg -n 'unmatched' test/letflow/modules/maintenance`
found no module test for it on the cited source revision.
