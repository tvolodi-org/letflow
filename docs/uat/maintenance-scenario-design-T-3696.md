# Maintenance UAT designs — T-3696

Design only. No QA preflight, login, request, browser visit or scenario run was made.
The PM instruction in T-3696 says: “DOCS / SCENARIO FILES ONLY” and “DESIGN ONLY:
nothing is run on QA (D-194: the runner plays the scenarios later).” D-194 is
quoted here from the task instruction, not presented as an independently opened record.
All eight new runner files retain `dry_run.blocked_by`. A local check passing is
not acceptance evidence. The map's implementation statuses and the requirement
register's statuses are unchanged.

Source revision: origin/main `1d45fc4f23d716a296cafd518257d2bbe70ce393`.
Paths below are relative to this product repository; `product/` in the task
description refers to this same tree, not a directory to create inside it.

Scope: the home tenant is `qoimeks-qa2`; the foreign tenant is `sss-rehearsal2`.
Actors: roster membership checked in `test/fixtures/uat/actors.yaml:149` and
`:179`; source-defined permissions checked below; no live login was verified.
Host and screens: code routes and components read; hosts were not probed under
the design-only instruction.
Data: active synthetic asset card with a nonempty organisation unit required;
setup and isolated restoration are missing prerequisites, not an assumed seed.
Executable: existing API, upload and read-poll runner kinds only; each task
lookup is tied to the created order's own instance, not the newest task.
Dry run: NOT RUN by instruction; `uat.sh preflight` was not invoked either.

## Gap inventory and this PR's boundary

Measured from the map and runner files, before edits:

```text
python3 -B -c 'import json,pathlib; entries=json.load(open("docs/bp/maintenance.json")); covered=set(); [covered.update(([x["bp_entry"]] if isinstance(x.get("bp_entry"),str) else x.get("bp_entry",[]))) for p in pathlib.Path("test/uat/processes").glob("*.json") for x in [json.load(open(p))]]; print("\n".join(e["id"] for e in entries if e["id"] not in covered))'
```

The initial missing set was 01–13, 20 and 21: fifteen processes. The existing
security runner scenarios cover 14–19, 22 and 23. Prefix every number in this
paragraph with `BP-MAINTENANCE-`.

| Process | Deliverable / remaining work | Readiness |
|---|---|---|
| BP-MAINTENANCE-01 | `test/uat/processes/BP-MAINTENANCE-01.json`: report, replay, changed-key refusal, permission and foreign-company refusals | READY source; WAITING FOR environment/reset task |
| BP-MAINTENANCE-02 | `test/uat/processes/BP-MAINTENANCE-02.json`: exact synthetic PNG, replay, reads, rejection, late-upload refusal | READY source; WAITING FOR environment/reset and scanner availability |
| BP-MAINTENANCE-03 | `test/uat/processes/BP-MAINTENANCE-03.json`: read/review/reject, blank and repeated rejection refusals | READY source; WAITING FOR environment/reset task |
| BP-MAINTENANCE-04 | `test/uat/processes/BP-MAINTENANCE-04.json`: request to order, linked references, contradictory/duplicate source refusals | READY source; WAITING FOR environment/reset task |
| BP-MAINTENANCE-05 | `test/uat/processes/BP-MAINTENANCE-05.json`: assign, reassign and read the same task's addressee | READY source; WAITING FOR environment/reset task |
| BP-MAINTENANCE-06 | `test/uat/processes/BP-MAINTENANCE-06.json`: named person's My Tasks claim/completion, wrong addressee and foreign completion refused | READY source for existing roster storekeeper; TASK_WORKER-only proof remains BLOCKED by missing home actor |
| BP-MAINTENANCE-07 | `test/uat/processes/BP-MAINTENANCE-07.json`: My Tasks close, closure refusals, immutable work record after refused reassignment | READY source; WAITING FOR environment/reset task |
| BP-MAINTENANCE-08 | `test/uat/processes/BP-MAINTENANCE-08.json`: equipment/status-filtered list, own-record read, invalid filter and access refusals | READY source; WAITING FOR environment/reset task |
| BP-MAINTENANCE-09 | Independent manual request-screen walk in `docs/uat/maintenance-manual-walks-T-3696.md` | READY screens; WAITING FOR environment/reset task; no module browser runner kind |
| BP-MAINTENANCE-10 | Independent manual order-screen walk in the same manual file | READY screens; WAITING FOR environment/reset task; no module browser runner kind |
| BP-MAINTENANCE-11 | Independent manual phone/PWA walk in the same manual file | READY screen code; WAITING FOR named TASK_WORKER roster/provisioning task and environment; device/browser required |
| BP-MAINTENANCE-12 | Manual export protocol in the same manual file; runner automation deferred to second task | READY export source; WAITING FOR credential custodian and runner mount support |
| BP-MAINTENANCE-13 | Manual owner-list protocol in the same manual file; runner automation deferred to second task | READY import source; WAITING FOR credential custodian, isolated platform fixture/reset and runner mount support |
| BP-MAINTENANCE-20 | Manual credential-separation protocol in the same manual file; runner automation deferred to second task | READY authentication source; WAITING FOR both credential custodians and runner mount support |
| BP-MAINTENANCE-21 | Manual absence/unmatched-route review in the same manual file; no fabricated voice/hardware/webhook workflow | WAITING FOR unmatched-route test/tooling task before an executable negative walk |

This is fourteen product files: eight runner JSON files, one PNG fixture, this
note, one manual-walk file, the JSON/Markdown map pair and the existing chain.
Each new runner is registered in `test/uat/chains/rc-maintenance.json` with its own
`dry_run` selection, so the chain uses its home tenant and preserves its blocker.
The seven remaining “no runner scenario” map entries are deliberate; the manual
walks are not counted as runner coverage or machine-proven results.

Second task: runner coverage for 12, 13 and 20 after credential/mount support;
unmatched-route coverage for 21 after its prerequisites. Browser/device
automation of 09–11 belongs to a later tooling task, not product work in this PR.
No task identifiers for these prerequisites were supplied. They are **unqueued
requests for the PM/operator to queue**, not claims that a board dependency exists.

## Source and permission checks

* Requirements opened: `docs/requirements.yaml`, full entries REQ-893–900.
  REQ-894 defines requests, REQ-895 photos, REQ-896 order/task life and
  REQ-897 the done/close record. REQ-898–900 define the web and phone views.
  Their pending register status does not prove the absence of implementation.
* `docs/migration/decisions/0092-maintenance-vs-mes-core-equipment-state.md`,
  “What is not in question” and “Decided”: equipment remains an asset card;
  parts stay in stock; there is one future owner of equipment state/downtime.
  These scripts create no equipment master, downtime history or parts register.
* Decision `0055-module-upgrade-migration-uninstall.md`, D7: computed
  administrator grants and the permission matrix; this PR changes no grant.
* `lib/letflow/modules/maintenance/maintenance.ex:87`: manifest 0.5.0,
  dependency assets, three permissions, empty role grants.
  `lib/letflow/api/authorization.ex:2163` is the PLATFORM_ADMIN catch-all;
  `:2166` excludes scoped task work for TENANT_ADMIN; `:2173` grants the
  remaining tenant-scope permissions. No tenant actor gets PLATFORM_ADMIN.
* `lib/letflow/api/authorization.ex:2353`: STOREKEEPER already has TasksRead,
  TasksComplete and EntitiesQuery, and has no maintenance permission from
  `maintenance.ex:95`. `lib/letflow/tasks.ex:736` / `:758` permits completion
  by the user to whom a task is addressed; `orders.ex:129` checks an active
  tenant user for assignment. REQ-896 describes the technician as “any user
  of the tenant, a TASK_WORKER included”. The named storekeeper can therefore
  exercise an assigned inspection using existing grants. This is not a new
  technician role and is not proof of a TASK_WORKER-only account.
* `lib/letflow/modules/maintenance/router.ex:50`, `:90`, `:125`, `:158`:
  MaintenanceRequestCreate for reporting; MaintenanceOrderManage for reject,
  create-order and assignment; MaintenanceRead for record reads. A storekeeper
  has none of these module atoms. Task claim/complete uses TasksComplete
  (`lib/letflow/routers/tasks.ex:164` / `:167`). Read operations in refusal
  steps likewise use their own route atom, not the task approval rule.
* Request views: `requests.ex:450`; order views: `orders.ex:768`.
  `test/letflow/modules/maintenance/requests_router_test.exs:154`, `:212`,
  `:232`, `:274`, `:302` verify report/replay/review/refusals.
  `test/letflow/modules/maintenance/orders_router_test.exs:221`, `:261`,
  `:321`, `:335`, `:353`, `:368`, `:428` verify order creation, addressing,
  completion, closure, cancellation and isolation. Handler writes are in
  `lib/letflow/modules/maintenance/handlers.ex:49` and `:68`.
* Photo body and response: `lib/letflow/modules/maintenance/photos.ex:52`,
  `:88`, `:129`; `test/letflow/modules/maintenance/request_photos_router_test.exs:150`,
  `:185`, `:196`, `:208`. The PNG is a decodable synthetic red pixel,
  not a real person's photo. Its exact bytes are in the fixture and its
  SHA-256 is recorded in the photo scenario. The runner supports one original
  file plus a caption; optional-thumbnail multipart needs a later runner task.

## Preconditions that must be delivered first

**WAITING FOR “Provide a resettable CMMS acceptance fixture and verified roster
access” (unqueued; PM/operator must assign a real task id).** Before lifting any
blocker, that task must establish both actual roster tenants, their hosts,
interactive logins, installed dependencies, maintenance enablement and a
synthetic active equipment card with an organisation unit. It must provide a
disposable/resettable environment and prove that restoring it removes this
walk's issued records and restores the starting state. It must not repurpose a
tenant reserved as untouched by another scenario.

The source default is false (`config/config.exs:201`,
`lib/letflow/modules/maintenance/flag.ex:17`); this is **not** an observation of
the deployed setting. No deployed setting or scanner state was inspected.
The task must prove enablement with the authorised business call at acceptance,
not merely with a health or credential probe.

`scripts/uat/client1_workbook.py:36` runs the stock generator and converter.
It does not provision the CMMS card, actors, requests or orders. The existing
`test/uat/fixtures/asset_card.json` creates a card without an org unit, so it
cannot satisfy CMMS creation. These designs do not silently reuse it. They
select an eligible card at run time, fail if absent, and invent no seeded ids
or baseline counts. The Client 1 style is synthetic, runtime-read data only;
the retired real Client 1 tenant is never used.

**WAITING FOR “Provision a TASK_WORKER-only CMMS acceptance actor” (unqueued).**
`actors.yaml:149`–`:165` supplies no TASK_WORKER login in qoimeks-qa2. Do not
claim that storekeeper success proves that role. The manual phone walk is
BLOCKED before any steps for that missing actor; no login or role is invented.

## Cleanup and process classification

Requests are single document forms plus a review action, not a separately
started routed process. Each work order is a business process: work and close
are human tasks of `maintenance_work_order` (`priv/modules/maintenance/pack.json:60`,
`:78`). Photos and reads are supporting functions; export/import are platform
services. The map's historical `executed_by: direct` is not changed here.

No order-view field exposes its instance id. The scripts read only their own
managed record through the supported query route
(`lib/letflow/routers/entities.ex:420`, `:1275`, `:2170`), then list tasks
with that exact instance and select the node by name
(`lib/letflow/routers/tasks.ex:184`, `:873`). GET polling uses the runner's
existing poll kind. `scripts/uat/runner.py:2865` hardwires wait_task to
`variables.document_id`; `orders.ex:307` supplies six different variables.
Therefore no CMMS task is found by document matching or an unfiltered list.

Cleanup first recovers the instance by the saved order id, including failure
immediately after creation, and cancels only that instance. Request-only walks
reject their own request. A completed/cancelled instance returns the known 409
(`lib/letflow/routers/instances.ex:872`, `:875`); an ordered/rejected request
likewise refuses another rejection. No generic-record delete is attempted:
managed types are protected, and `maintenance/router.ex:179` has no delete.
**Terminalisation is not restoration**: issued numbers, records, photos and
history remain. Every file states this limitation and is blocked until the
isolated reset prerequisite exists. No broad residue allowance is added.

Neither work completion nor closure posts to a register or ledger
(REQ-897; `handlers.ex:49`, `:68`). Spare-parts consumption is explicitly
outside slice 1 (REQ-893 “Not in slice 1”; `docs/cmms/scope-draft.md`, section 7).
Search used: `rg -n 'parts|issue|stock' lib/letflow/modules/maintenance/*.ex`;
hits are document issuing/comments/string splitting, not a parts workflow.
No parts process exists in this map to walk. A future parts design must name
the stock issue ledger, the approve event and the explicit administrator post
and reversal tasks; this PR promises no stock movement or stock cleanup.

## Expectation corrections and proof boundaries

EXPECTATION CORRECTIONS: 6. Use page_size rather than the neighbouring scripts'
ignored query limit; require an active card with an org unit rather than any
card; read identities from the caller's own access response; bind tasks to the
order's instance rather than newest pending; avoid document-based wait_task
because CMMS does not supply that variable; call cancellation/rejection
terminalisation rather than restoration. These are design corrections measured
while checking the source, not six claims of product defects.

No unverified literal UI label is an expectation in the API files. Manual
steps describe controls by purpose, with component and catalog references
outside the numbered steps. Expected outcomes come from the named requirements;
the code and tests were checked for consistency, not used to override them.
Database rollback seams, notification delivery, full list pagination, upload
caps/scanner failures and TASK_WORKER-only completion are expressly not proved
by this slice. Each file states its own exclusions.

Local validation results and any environment limitations are reported in the
T-3696 handoff; acceptance evidence belongs to the later runner workflow.
