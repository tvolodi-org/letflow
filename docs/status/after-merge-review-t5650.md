# After-merge review: the after-commit trigger outbox, extension points, the two build slices and the asset expiry reminder (T-5650)

Date: 2027-01-01 (UTC). Reviewed tree: `origin/main` at `9c0b77f61`, merged into the task branch
before the review. The trunk moved six commits later (`1f12919fa`, `d3872cc3e`, `26af6cdfd`,
`37bfd9ae7`, `a8b64cb25`, `bb9f94b15`); of the files this review cites only
`docs/requirements.yaml` and `docs/status/requirement-sync-batch2.md` changed, and neither is a
code file an evidence line depends on, so every line citation below still holds against the tree
the branch now carries. The two decision records this page cites by line
(`docs/migration/decisions/0067-after-commit-trigger-outbox.md` and
`docs/migration/decisions/0071-extension-points-in-module-processes.md`) changed on 2027-01-02 under
the correction task T-5687 (F-560-1 and F-568-1 to F-568-3 were corrected in them; F-606-1, F-606-3,
F-754-1 and F-754-2 in `docs/requirements.yaml`), so the line citations into them, and the quotes
of them, are read at `9c0b77f61`, the revision this page names; the findings below are unchanged.
In that same correction the register entry of REQ-754 was set to `done` (all five of its criteria
are proved in the tree); the entries of REQ-560, REQ-568 and REQ-606 stay open.
Reviewer: the team's AI agent on task T-5650. The verdicts below answer
the
REVIEWER and SECURITY-REVIEWER questions after the merge. They are not an owner confirmation and
they ratify no decision record. This review fixes no finding of its own; a finding closed later
carries a "Fixed by" note under it (F-606-2 was closed by T-5686 on 2027-01-02).

## Verdicts

| Requirement | Subject | REVIEWER | SECURITY-REVIEWER | Register |
|---|---|---|---|---|
| REQ-560 | decision 0067, after-commit trigger outbox (Record T) | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-568 | decision 0071, extension points in module processes | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-606 | slice T-2, the outbox table and the same-transaction insert | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-617 | slice S4, the update plan and apply read the overrides | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-754 | assets C12, the expiry reminder of intangible assets | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |

Every requirement is left open: each one has at least one finding below, and the two decision
records (0067, 0071) are still `PROPOSED` and unratified, so nothing here closes them. The
Sign-off sections of the two records are not edited: the verdicts live in this file and in the
register, and the owner still has to ratify the records themselves.

What the merged pull requests recorded before this review: #3216 (REQ-560) and #3245 (REQ-568)
carry a REVIEWER line and `SECURITY-REVIEWER: N/A`; #3514, #3526 (REQ-606) and #3539 (REQ-617)
carry no body at all but a local file path, so no verdict line; #3966 (the first half of REQ-754)
carries a SECURITY-REVIEWER PASS line and #6170 (the second half) carries `SECURITY-REVIEWER: N/A`.

## Tests run for this review

Through `project/scripts/lf.sh test`, in the task worktree, with the task's own database
partition. Line numbers in this file are those of `9c0b77f61`; the files cited did not change in
the merge.

- REQ-560, three files in one run (the claim, the run and the result transaction the section
  above names): `test/letflow/record_triggers/worker_test.exs`,
  `test/letflow/record_triggers/runner_test.exs`,
  `test/letflow/record_triggers/apply_test.exs` — 62 passed, exit 0.
- REQ-754, four files in one run: `test/letflow/notification_templates/registry_test.exs`,
  `test/letflow/modules/assets/reminders_test.exs`,
  `test/letflow/modules/catalog_reminder_test.exs`,
  `test/letflow/scheduler/module_reminder_sweep_test.exs` — 34 passed, exit 0.
- REQ-617, three files in one run: `test/letflow/definitions/pack_update_overrides_test.exs`,
  `test/letflow/routers/solution_packs_update_overrides_test.exs`,
  `test/letflow/definitions/pack_update_plan_test.exs` — 38 passed, exit 0.
- REQ-606, eight files in one run: `test/letflow/record_triggers/outbox_test.exs`,
  `outbox_backlog_test.exs`, `outbox_http_test.exs`, `outbox_step_writes_test.exs`,
  `test/letflow/record_triggers_outbox_migration_test.exs`,
  `test/letflow/engine/record_trigger_backlog_engine_test.exs`,
  `test/letflow/routers/entities/record_triggers_backlog_http_test.exs`,
  `test/letflow/support/tenant_fixture_test.exs` — 83 passed, exit 0.
  The first run of the same eight files ended `exit 1` with "the chunk failed without a failing
  test in its log" while all 83 tests passed; the log carries the shared-cluster
  `TenantSchemaReaper guard read` warnings of other partitions
  (`foreign_tags=["letflow_mixtest_1289", "letflow_mixtest_3821688", ...]`). The second run of the
  same files is green. No product file of this review is in that tree: the diff of this task is
  docs only.
- Static checks, `project/scripts/lf.sh lint`, which runs `mix letflow.check.static`
  (`mix letflow.check_boundaries` is one of its steps), output quoted in the PR body of this task.

## REQ-560: decision 0067 (after-commit trigger outbox, Record T)

### The decision in plain words (to read before any ratification)

**What it decides.** A tenant script may be attached to a record type and an event (created,
updated, deleted). When such a record is written, the platform writes one durable row (an "outbox
row") in the SAME database transaction as the record write. A later worker claims that row and runs
the script; the script's declared writes are applied in a separate transaction, keyed by the row id
so they take effect exactly once. The record write is never undone by a trigger: a trigger runs
after the commit.

**Who may do what.** A tenant administrator binds a published script version to a type and an
event. Binding a module-managed type is refused. The script runs under the existing sandbox, with
the existing heap cap and admission control; it never touches the database itself.

**What cannot be undone.** Nothing the record says is undone by this record: it is a decision, not
code. Slice T-2 (REQ-606) built the table and the insert; slice T-3 (REQ-615) built the claim
worker and slice T-4 (REQ-628) built the script run and the result transaction. Both later slices
are on main.

**What exists today.** The table `record_trigger_outbox`, the same-transaction insert, the loop
suppression and the per-tenant backlog cap; and, since T-3 and T-4, the claim of one due row per
tenant with its lease (`lib/letflow/record_triggers/worker.ex::claim_next/1`,
`lib/letflow/record_triggers/worker.ex::lease_ms/0`), the lease sweep with its retry cap and its
backoff (`lib/letflow/record_triggers/worker.ex::sweep_expired_leases/2`,
`lib/letflow/record_triggers/worker.ex::backoff_ms/1`), the run of the pinned script
(`lib/letflow/record_triggers/runner.ex::run/2`) and the result transaction with its terminal
compare-and-set (`lib/letflow/record_triggers/apply.ex::apply_result/3`,
`lib/letflow/record_triggers/apply.ex::finish/4`); a dead row gets its `record_trigger` DLQ entry
in the same transaction and one audit record after it
(`lib/letflow/record_triggers/apply.ex::finish_dead/4`). What keeps the feature inert in a default
deployment is the flag, not a missing worker: `config/config.exs`, line 216 is
`config :letflow, :record_triggers_enabled, false`, and the worker child is started by default
(`lib/letflow/supervisor/pollers.ex::record_trigger_worker_children/0`) but reads nothing while
the flag is off.

**What is still missing.** The tenant routes of slice T-5 (to list, count and requeue the dead
rows) and the whole of slice T-6 (the dry-run and the UAT scenarios) are not on main, and D9's
"Not in the list" still holds: the bulk-import volume, the pruning of `done` rows, and a trigger
on a managed type.

**Open points for the owner.** The record's "Not decided here" lists them: the owner's tolerance
for a delayed or dead-lettered trigger, the numeric values above the 0053 D7 maxima, the backlog
cap (10 000) and the depth cap (3) as final figures, the pruning of `done` and `dead` rows,
triggers on managed types, the HTTP status numbers, and the bulk-import volume.

### Evidence

- Criteria 1 to 9 are met by the merged file
  `docs/migration/decisions/0067-after-commit-trigger-outbox.md` (461 lines, commit `5ac67bc29`,
  which touched that one file only): the status line (line 3), the date (line 5), the Depends-on
  line naming 0050, 0051, 0053, 0054, 0061, 0062 and 0065 with GH #2534 (lines 9 to 16), the map
  of the description's items (1) to (7) onto D1 to D9 (lines 21 to 33), the normative atomicity
  paragraph with the worked example (D1, lines 43 to 82), the delivery guarantee with the
  idempotency key `record_trigger:<outbox row id>:<line index>` (D3, lines 135 to 196), the outbox
  facts with the claim query `FOR UPDATE SKIP LOCKED` (line 103), the lease length of 30 s and the
  retry cap of 10 (lines 106 to 108), the existing code it read and the ruling for each (the table
  at lines 110 to 122), the INV-1 and INV-3 rules (D8, lines 343 to 362), the failure mapping with
  one test per row required (D7, lines 309 to 341), the slices T-1 to T-6 each with a
  `[SECURITY-REVIEWER: mandatory]` marker (D9, lines 364 to 399), the "Consistency with earlier
  records" section for 0050, 0051, 0053, 0054, 0061, 0062 and 0065 with the amended sentences
  quoted (lines 401 to 433), and the "Not decided here" section (lines 435 to 446).
- The code facts of the record were re-read against the tree and hold:
  `lib/letflow/engine/script_task_dispatcher.ex::lease_ms/0` is 5 s + 2 s + `max(lease_margin_ms, 1 s)`
  with `lease_margin_ms` 23 000 (lines 75, 162 to 166) — the 30 s of D2; `busy_backoff_base_ms` 500
  and `busy_backoff_cap_ms` 30 000 (lines 77 to 78) — the backoff of D2; `busy_retry_limit` 10 (line
  76) — the retry cap of D2; the candidate read at `limit(8)` (line 405) and the re-select at
  `limit(1)` (line 421) — the claim of D2; `lock_and_claim/2` (line 415) — the idiom D2 names; the
  files D2 names all exist (`script_task_dispatcher/poller.ex`, `service_task_dispatcher.ex` and
  its poller, `dlq.ex`, `dlq/entry.ex`, `webhooks/delivery.ex`, `plugs/api_pipeline.ex`), and the
  only mention of an outbox in `plugs/api_pipeline.ex` is the provenance row for the never-built
  `Letflow.Plugs.OutboxCap` (line 91) — as D2 states. `Records.step_key_prefix/0` (line 963) and
  the reserved-key refusal (lines 1364 to 1367) are as D3 states.
- Criterion 10 is not met by the merged change: the record's Sign-off section reads
  "SECURITY-REVIEWER: pending … REVIEWER: pending" (lines 460 to 461) and PR #3216 answered
  `SECURITY-REVIEWER: N/A` with the reason "docs-only decision record". The record sets the
  tenant-data storage, authorisation and sandbox rules of slices T-1 to T-6, so the gate cannot be
  N/A for it. This review supplies the missing verdicts in this file.

### Findings

- **F-560-1 (minor): the reason D3 gives for not using `Records.command_multi/3` is no longer
  true.** D3 (line 152 to 153) says the function "accepts only `kind: :create`
  (`check_step_command/1` answers `{:command_kind_not_supported, kind}` otherwise)". On main it
  accepts `:update` as well: `lib/letflow/entities/records.ex`, line 1218 is the `:create` clause,
  line 1237 is the `:update` clause, and the `@spec` at lines 1208 to 1211 declares
  `kind: :create | :update`. The clause was added on 2026-11-09 (commit `e1b194f54`, the Assets G2
  hand over); at the merge of the record (`5ac67bc29`) only `:create` existed, and D3 names the
  revision it read ("the code read on 2026-10-25"). The conclusion of D3 still holds on its other
  two grounds (the function refuses a caller-supplied `idempotency_key` or `line_key`, and it
  derives `sys:step:` keys from a mandatory `%StepSource{}` a trigger has none of), so no slice
  changes; but the sentence a reader checks first is false on main and should be re-worded.
  **Fixed by T-5687 on 2027-01-02:** decision 0067 D3 now says that `Records.command_multi/3` accepts `kind: :create` and `kind: :update` and names the revision it read; the conclusion of D3 stands on its other two grounds, so no slice changes.
- **Note (read, not a defect):** D3 says the `record_trigger:` idempotency-key prefix is reserved
  by slice T-4 ("slice T-4 adds it to the reserved-prefix refusal so that no request or process
  step can supply one"). That reservation is on main: it landed with slice T-4 part A (commit
  `684e5d52b`, PR #3545), and `lib/letflow/entities/records.ex::reject_reserved_key/2` refuses any
  `idempotency_key` carrying that prefix for every caller that passes no lineage, in create (line
  455), upsert by external ref (line 596), update (line 823) and delete (line 915). Only a caller
  that passes a validated `:trigger_lineage` — the worker, which takes it from the claimed row —
  may supply the prefix. The point D3 wanted is settled; nothing of it is left to land.
- **Note (history):** the record's Status line reads `PROPOSED` (line 3) and the owner has not
  ratified it. Nothing in this review ratifies it.

## REQ-568: decision 0071 (extension points in module processes)

### The decision in plain words (to read before any ratification)

**What it decides.** A module version may declare named "extension points" (sites) in its
manifest, on its own process definitions. A tenant attaches one of its own published scripts to a
named site; the attachment is a row in the tenant schema; the module's own process definition and
pack document are never changed by it.

**Who may do what.** The record recommends the existing `DefinitionsWrite` permission for attach
and detach (the owner has not ruled on it: open point OP-9). The attached script still needs
`ScriptsPublish` by a person; a module never publishes one.

**What cannot be undone.** An upgrade that keeps the point's name and kind keeps the attachment;
an upgrade that removes, renames or narrows a point makes the attachment inactive and lists it —
never deletes it. An instance keeps the definition version it started on.

**What exists today.** Only the record. Slice X1 (REQ-574) has since built the manifest
declaration and the site check; X2 to X6 are not on main.

**Open points for the owner.** OP-1 to OP-9: the kinds of attachment, before or after the site, the
failure of an attachment, several attachments per point, pinning, the manifest shape and the point
checks, the engine lookup and dispatch, the narrowed contract, and the permission for attach and
detach.

### Evidence

- Criterion 1 is met: `docs/migration/decisions/0071-extension-points-in-module-processes.md`
  (commit `651c1d572`, that one file only) names REQ-568 (line 7), quotes the 0039 D7 sentence
  "Extension points are a later decision once that registry exists" (line 9; the sentence is at
  `docs/migration/decisions/0039-platform-module-solution-layering.md`, line 195 to 196), says that
  0053 D0 supersedes the client-scripts paragraph and that this record is the deferred decision
  (line 9), and cites 0055 for upgrade survival (line 11).
- Criterion 2 is met: the "What main already has" section (lines 33 to 42) cites 0039 D7, 0053 D0,
  D1, D2, D3, 0054 D1, 0055 D4, D6 and D8 by file path.
- Criteria 4 to 9 are met: D1 and D3 state that the module's definition row and pack document are
  not changed by an attachment (lines 50 and 80); D4 states the refusals and the warnings of an
  upgrade and keeps an attachment inactive rather than deleting it (lines 101 to 107); D3 lists
  every engine file a slice is expected to touch with the paragraph that permits it, and marks
  every change that 0053 or 0054 does not permit as an open point instead of a decision (the
  table at lines 84 to 91, plus OP-5, OP-6 and OP-7); D5 is a boundary section against REQ-562
  and REQ-550 (line 115); D7 names INV-1, INV-3, INV-5 and INV-10 and requires a cross-tenant
  negative test in every route slice (lines 129 to 138); D9 lists X1 to X6, each with its
  `depends_on` and the SECURITY-REVIEWER gate of the table, route and run-time slices (lines
  146 to 157).
- The code facts of the record hold where they still exist: `lib/letflow/engine/pin_resolver.ex`
  has `pin_for/3` (line 935); `lib/letflow/engine/pin_rebind.ex` exists;
  `lib/letflow/definitions/graph.ex` exists; `lib/letflow/modules/module.ex` declares the
  `manifest/0` callback (line 217). 0065 D4 is "Entity-type pinning" and does bind the script
  through a tenant-schema row, as D3's reason states
  (`docs/migration/decisions/0065-entity-pre-write-script-hook.md`, line 137 to 151).
- Criterion 10 is not met by the merged change: the Sign-off section reads
  "SECURITY-REVIEWER: pending, not yet reviewed … REVIEWER: pending, not yet reviewed" (lines 183
  to 184), and PR #3245 answered `SECURITY-REVIEWER: N/A`. This review supplies the verdicts.

### Findings

- **F-568-1 (minor): criterion 3 is only partly met — four of the nine sections have no "reasons"
  line, and D9 has neither.** The criterion asks that each of D1 to D9 "states its decision,
  reasons and the sources opened with file paths". D1 to D5 carry both (lines 52/56, 74/76, 95/97,
  109/111, 117/119); **D6** (lines 121 to 127), **D7** (lines 129 to 138) and **D8** (lines 140 to
  144) carry sources but no reasons, and **D9** (lines 146 to 157) carries neither. The
  requirement's own sync note already carries the caveat for D9; D6, D7 and D8 are the same class.
  **Fixed by T-5687 on 2027-01-02:** decision 0071 D6, D7 and D8 carry a reasons line and D9 carries reasons and sources.
- **F-568-2 (minor): the "present state" section describes a tree that has moved.** Line 42 says
  "`lib/letflow/engine/service_task.ex` has `@type route_kind :: :inline_url | :catalog_service |
  :script`" — the type has six members today (`lib/letflow/engine/service_task.ex`, line 86 to 87:
  `:notify` was added on 2026-11-25 in `0c187d82d`, `:module_call` on 2026-11-28 in `ad7c74816`).
  The same line says "`grep -rni extension_point lib` prints nothing: no extension-point concept
  exists on main"; slice X1 (REQ-574, commit `a9fe52586`) has since built
  `lib/letflow/modules/catalog.ex`, line 1019 to 1027 (the `:extension_points` manifest key and its
  three validation errors) and `lib/letflow/definitions.ex`, line 3872
  (`Graph.check_extension_sites/2`). The section names no revision, so a reader cannot tell which
  tree it describes.
  **Fixed by T-5687 on 2027-01-02:** the "present state" section of decision 0071 names the revision it reads and states that slice X1 built the manifest declaration and the site check.
- **F-568-3 (minor): D6 names a file that no longer exists.** D6 (line 123) says the
  `DefinitionsWrite` permission is "held by TENANT_ADMIN and PROCESS_DESIGNER in
  `priv/permission_matrix/effective.golden`". That file was removed on 2026-12-17 (commit
  `b6908daf5`, the permission matrix per module); the golden is now
  `priv/permission_matrix/core.golden`, which does grant `DefinitionsWrite` to PROCESS_DESIGNER
  (line 537) and to TENANT_ADMIN (line 833), so the substance of D6 holds and only the pointer is
  stale.
  **Fixed by T-5687 on 2027-01-02:** D6 of decision 0071 names `priv/permission_matrix/core.golden`, the file that replaced `effective.golden` on 2026-12-17.
- **Note (not a defect):** the record's D2 and D3 leave the engine lookup and the dispatch to OP-7
  and mark them "not permitted by 0053/0054". That is the record being honest about its own
  limits, and it is why the record is not ratified by this review: the owner still has to settle
  OP-2, OP-6, OP-7 and OP-9 before slice X3 can be built.

## REQ-606: slice T-2 (the outbox table and the same-transaction insert)

### Evidence

- Criteria 1 to 7 and 9 to 11 are met by the merged code (commits `25798c03d` and `d31e86e76`):
  - AC1: `priv/repo/migrations/20261029200001_create_record_trigger_outbox.exs` creates the table
    under `if prefix() do` (line 22), with `status` defaulting to `pending` (line 40), `attempt`
    defaulting to 0 (line 41) and a partial index over the pending and running statuses (lines 50
    to 53); it is registered at `lib/letflow/tenant_provisioning.ex`, line 1210; the table-list pin
    carries the new name at `test/support/tenant_fixture.ex`, line 241 and the count at
    `test/letflow/support/tenant_fixture_test.exs`, line 331 is 128 (the requirement's own figure, 74,
    is its writing-time value).
  - AC2: with the flag false the write Multi is returned unchanged
    (`lib/letflow/entities/records.ex`, lines 1502 to 1512); the flag defaults to false at
    `config/config.exs`, line 216 and `config/test.exs`, line 427.
  - AC3, AC4: the insert is a step of the write's own `Ecto.Multi`
    (`lib/letflow/entities/records.ex`, line 1420), placed after the sequence assignment and before the
    audit row (the "item 5b" position of 0067 D2); the step path reaches it at
    `records.ex`, lines 1071 and 1092; the test R5b reads the real SQL and shows
    `seq < read < insert < audit < latest` and no lock on an existing row.
  - AC5, AC6: the lineage is read only from the `opts` channel
    (`records.ex`, line 439 and lines 656 to 657; `lib/letflow/record_triggers/outbox.ex::enqueue`); the
    suppression rules and the depth cap are in `lib/letflow/record_triggers/outbox.ex::decide`, the cap is 3
    (`config/config.exs`, line 221).
  - AC7: the backlog count is a bounded count over the partial index with no lock
    (`lib/letflow/record_triggers/outbox.ex::backlog_full?`), and the refusal is raised before the insert
    (`lib/letflow/record_triggers/outbox.ex::enqueue`);
    the cap defaults to 10 000 (`config/config.exs`, line 228).
  - AC9, AC13: `:trigger_backlog_full` is not in `@service_refusal_codes`
    (`lib/letflow/engine.ex`, lines 4347 to 4356), the service and script routes treat it as contention
    (`lib/letflow/engine.ex`, lines 8329 to 8331), the HTTP answers are 503 with the body
    `{"error": "trigger_backlog_full"}` and a `Retry-After` header
    (`lib/letflow/routers/entities/record_writes.ex`, lines 619 to 620 and 655 to 656,
    `lib/letflow/api/response.ex`, line 430 to 444), and the import upsert answers the same
    (`lib/letflow/routers/entities/record_import.ex`, lines 177 to 190).
  - AC10: every query carries the `:prefix` of the write's tenant
    (`lib/letflow/record_triggers/outbox.ex::enqueue`,
    `lib/letflow/record_triggers/outbox.ex::backlog_full?`,
    `lib/letflow/record_triggers/outbox.ex::insert_rows` and
    `lib/letflow/record_triggers/outbox.ex::suppress!`); the table has no `tenant_id` column.
- Criterion 8 is met for `Records` and `StepWrites` (`records.ex`, line 1155 to 1158,
  `lib/letflow/entities/step_writes.ex`, line 1286) and **not met for `HandlerWrites`** — see F-606-1.
- Criterion 12 is not met by the merged change: PR #3514 and #3526 carry a local file path as their
  whole body, so there is no `## Gates` block and no verdict line, and nothing is recorded in the
  repository either. This review supplies the verdicts.

### Findings

- **F-606-1 (major): the `HandlerWrites` half of criterion 8 cannot be met, and is not met.** A
  binding is refused for a module-managed type
  (`lib/letflow/record_triggers.ex`, lines 275 to 278, `require_unmanaged/2` answering
  `{:error, :entity_type_managed}`), and `HandlerWrites` writes only module-managed types. A
  handler write therefore never matches a binding, never reads the backlog count and can never be
  refused with `trigger_backlog_full`. The slice's own test says exactly this
  (`test/letflow/record_triggers/outbox_step_writes_test.exs`, line 32 to 35), and the mapping is
  proved only at the unit level, for a handler-range key
  (`test/letflow/record_triggers/outbox_backlog_test.exs`, line 309 to 325). Criterion 8 ("one test
  through a `HandlerWrites` write … with a full backlog, show the refusal and that nothing is
  committed") is therefore not satisfied, and cannot be satisfied while a binding on a managed
  type is refused. The requirement's sync note already carries this caveat; it needs to be
  recorded as an unmet criterion, not as delivered.
  **Fixed by T-5687 on 2027-01-02:** criterion 8 of REQ-606 now carries the HandlerWrites half as unmet and says why it cannot be met.
- **F-606-2 (minor, closed by T-5686): the loop-suppression counter had no production
  subscriber.** The
  suppression emits `[:letflow, :record_triggers, :loop_suppressed]` with `%{count: 1}`
  (`lib/letflow/record_triggers/outbox.ex::suppress!`) and the module's own doc calls it a
  counter, but in the reviewed tree (`9c0b77f61`) `lib/letflow/metrics/registry.ex` attached no
  such family, so nothing counted the suppression and no metric exposed it. Criterion 5's "the
  counter is incremented" holds only in the sense that an event is emitted; the test attaches its
  own handler to observe it (`test/letflow/record_triggers/outbox_test.exs`, line 509).
  **Fixed by T-5686 (2027-01-02):** the metrics registry now attaches to
  `[:letflow, :record_triggers, :loop_suppressed]` and counts it as
  `letflow_record_triggers_loop_suppressed_total{reason="in_chain"|"depth_cap"}`, the reason
  allow-list derived from `lib/letflow/record_triggers/outbox.ex::suppression_reasons` (the
  closed set the outbox itself emits), and the family is exposed by `GET /metrics`.
- **F-606-3 (minor): the requirement text and decision 0067 D6 say the backlog count is read
  whenever a binding matches; the code reads it only when a row would actually be inserted.** The
  requirement's description (d) and 0067 D6 ("the check runs ONLY when at least one active binding
  matches the write's type and event") are looser than the code, which counts only when the insert
  will happen (`lib/letflow/record_triggers/outbox.ex::enqueue`; the test B3 at
  `test/letflow/record_triggers/outbox_backlog_test.exs`, line 231 to 287 asserts it). The code's
  behaviour is the safer one and follows 0067 D4 ("the write that would have raised the refused
  trigger still commits"); the two texts should be aligned to the code. No code change is needed.
  **Fixed by T-5687 on 2027-01-02:** the description of REQ-606 and decision 0067 D6 now say that the backlog count is read only when a row would actually be inserted.
- **Note (history):** PR #3514 and #3526 carry no summary, so the migration file and the way
  existing tenants get the table cannot be read from the merge record; the migration's own
  registration at `lib/letflow/tenant_provisioning.ex`, line 1210 is the evidence.

## REQ-617: slice S4 (the update plan and apply read the overrides)

### Evidence

- Criteria 1 to 9 are met by the merged code (commit `9191d54a4`):
  - AC1: every plan entry carries `override` (`lib/letflow/definitions/pack_update_plan.ex`, line 112)
    and the wire reply omits the key when it is nil
    (`lib/letflow/routers/solution_packs.ex`, line 1019); the tests "five cases answer exactly as
    before, with no override key" and "a retired or an orphaned latest override changes nothing"
    (`test/letflow/routers/solution_packs_update_overrides_test.exs`, line 184 and line 258).
  - AC2: an advance writes one new version row with the same patch and `patch_hash`, status
    `active` and `made_against` the target version
    (`lib/letflow/definitions/solution_pack_overrides.ex`, lines 372 to 396), with one audit entry
    (`solution_pack_overrides.ex`, lines 488 to 511) and no item at all for an unchanged advance
    (`lib/letflow/definitions/solution_pack.ex`, line 1062).
  - AC3: an `override_conflict` entry sets `resolved` false and `has_unresolved_conflicts` true
    (`lib/letflow/definitions/pack_update_plan.ex::compute_pack_update_plan/5` and
    `lib/letflow/definitions/pack_update_plan.ex::blocking_conflict?/1`); the apply refuses with 409
    (`lib/letflow/definitions/solution_pack.ex`, lines 996 to 1003;
    `lib/letflow/routers/solution_packs.ex::render_update_apply/2`, lines 783 to 788);
    `keep_local` advances, `take_incoming`
    writes a new row with an empty patch and status `retired`
    (`solution_pack_overrides.ex`, lines 378 to 379), `merged` is refused with 422
    `override_merge_unsupported` (`solution_pack.ex`, lines 1017 to 1030;
    `lib/letflow/routers/solution_packs.ex`, line 803 to 804).
  - AC4: the override table is written by insert only. The grep of
    `Repo.update|Repo.delete|update_all|delete_all` over `lib/letflow/definitions/` returns hits
    in `promotion.ex`, `promotion_review.ex`, `promotion_review_store.ex`, `reactivation.ex` and
    `process_definition.ex` only — none on the override table; the source-scanning test sits at
    `test/letflow/routers/solution_packs_update_overrides_test.exs`, line 519.
  - AC5: the orphaned and property_gone rows keep the original patch
    (`solution_pack_overrides.ex`, lines 381 to 382) — but see F-617-2 for the difference in handling.
  - AC6: the override object has exactly `override_id`, `override_version`, `made_against`,
    `outcome` and the optional `warning`
    (`lib/letflow/definitions/pack_update_overrides.ex`, line 177 to 186;
    `lib/letflow/routers/solution_packs.ex`, line 1021 to 1036); the audit carries the ids and the
    `patch_hash`, never a patch value (`solution_pack_overrides.ex`, lines 496 to 504); the conditional
    `SolutionOverridesManage` check is on update-apply only
    (`solution_packs.ex`, line 218 and lines 726 to 731) and `update-review` keeps `:DefinitionsRead`
    (`solution_packs.ex`, line 214).
  - AC7: the overrides are read with the schema derived from the tenant id of the call
    (`pack_update_overrides.ex`, lines 52 and 61), the request body accepts only
    `target_version`, `theirs_artefacts`, `incoming_artefacts` and `resolutions`
    (`solution_packs.ex`, lines 607 to 618), and the source-scanning test is at
    `solution_packs_update_overrides_test.exs`, line 861.
  - AC8: the REQ-573 refusals run before any override read
    (`solution_packs.ex`, lines 733 to 739; `solution_pack.ex`, lines 798 to 799).
  - AC9: the arities of `compute_pack_update_plan/5` and `apply_pack_update/6` are unchanged
    (`lib/letflow/definitions.ex`, line 474; `lib/letflow/definitions/solution_pack.ex`, line 789); the
    REQ-380 comment above `authz_post "/:pack_id/update-apply"` is corrected
    (`solution_packs.ex`, lines 210 to 213); `docs/roles.md`, line 223 carries the sentence "also required by
    update-apply when the plan holds an override_conflict entry"; no route, permission atom or
    tenant table was added and `priv/permission_matrix/core.golden` is untouched.
- Criterion 10 is not met by the merged change: PR #3539's body is a local file path, so there is
  no `## Gates` block and no verdict, and decision 0069's Sign-off reads pending. This review
  supplies the verdicts. The PR also does not state what criterion 10 asks about the existing QA
  tenants: the status-constraint migration **was** needed
  (`priv/repo/migrations/20261029100001_create_solution_pack_overrides.exs`, line 31` carries
  `CHECK (status IN ('active','retired'))`, and
  `priv/repo/migrations/20261030100001_allow_orphaned_override_status.exs` widens it; registered
  at `lib/letflow/tenant_provisioning.ex`, line 1213 to 1214). That migration adds no table and no
  column and alters no existing row.

### Findings

- **F-617-1 (minor, closed by T-5685): `override_property_gone` is not treated the way `orphaned`
  is, although the record and criterion 5 said it was.** 0069 D3 reported an override property
  that is no longer on the closed list of the incoming version as `override_property_gone` and
  called it the same as an orphaned artefact; the record and criterion 5 now say what the code
  does, so the finding is closed. The code splits them: an `:orphaned` entry leaves the base row
  as it is (`lib/letflow/definitions/solution_pack.ex`, lines 1132 to 1141), while a `:property_gone` entry falls
  through to the classification clause and, for a `:clean_update`, advances the base to the
  incoming content (`solution_pack.ex`, lines 1165 to 1177). The slice's own test shows the difference:
  `action == "advanced_to_incoming"` for property_gone against `action == "left_unchanged"` for
  orphaned (`test/letflow/routers/solution_packs_update_overrides_test.exs`, line 601 against line 588).
  Advancing the base for property_gone is arguably the right call (the artefact is still in the
  pack; only the property is no longer overridable).
- **F-617-2 (minor): an orphaned override suppresses the pre-existing base-conflict refusal.**
  `lib/letflow/definitions/pack_update_plan.ex::blocking_conflict?/1` reads
  `(entry.classification == :conflict or outcome == :override_conflict) and not entry.resolved and
  outcome != :orphaned`; the last term vetoes the whole expression, including the **pre-existing**
  `:conflict` term. Before this slice an entry classified `:conflict` with no resolution row was
  refused with 409 `unresolved_conflict`; now, when the tenant also has an active override on that
  artefact, the conflict is silently skipped: the review answers
  `has_unresolved_conflicts == false` and the apply answers 200. Nothing is overwritten (the base
  row and the tenant's copy are left as they are), but the tenant's unresolved conflict is no
  longer reported and the rest of the apply proceeds where it previously did not. The slice's own
  test asserts that answer (`test/letflow/routers/solution_packs_update_overrides_test.exs`, line 572
  to 601, the case "theirs differs from base"). Criterion 1 covers only installs **without** an
  override, so no criterion covers this change of behaviour.
- **F-617-3 (minor, INV-8): the reader of the stored patch has no shape guard.**
  `lib/letflow/definitions/pack_update_overrides.ex::evaluate/5` reads
  `override.patch |> Map.keys() |> Enum.sort()` with no guard. The column is `jsonb NOT NULL`
  without a shape constraint
  (`priv/repo/migrations/20261029100001_create_solution_pack_overrides.exs`, line 29) and the REQ-596
  writer refuses a non-map (`lib/letflow/definitions/solution_pack_overrides.ex`, lines 609 to 617), so
  every row written by the product holds a map today; a row written by any other path (a data
  migration, a manual repair) makes `Map.keys/1` raise a `BadMapError` inside
  `compute_pack_update_plan/5` and answers a 500 on `POST /solution-packs/:pack_id/update-review`.
  The sibling writer guards the same input (`check_patch/4`); the reader does not.
- **Closed by T-5685 (2027-01-02): F-617-1, F-617-2 and F-617-3 are fixed.** F-617-1: the
  sentence of decision 0069 D3 and REQ-617's criterion 5 (and its description) now say what the
  code does for `property_gone` — the behaviour is unchanged: the artefact is still in the
  incoming pack, so the base row follows the incoming content and the override is written with
  status `orphaned` and audit action `property_gone`. F-617-2: an orphaned override no
  longer suppresses the pre-existing base conflict; the apply refuses it with 409
  `unresolved_conflict` again (`lib/letflow/definitions/pack_update_plan.ex::blocking_conflict?/1`).
  F-617-3: a stored patch that is not a map is read as an `override_conflict` and raises nothing
  (`lib/letflow/definitions/pack_update_overrides.ex::evaluate/5`,
  `lib/letflow/definitions/solution_pack_override/patch.ex`).
- **Note (not a defect of the slice):** the slice implements decision 0069, whose Sign-off is
  still pending, and REQ-617's own description says the slice "is implemented only once REQ-562
  records its sign-off and REQ-596 is on main". The code is sound against the record as written;
  the record is not ratified, so the slice rests on an unratified decision.

## REQ-754: assets C12 (the expiry reminder of intangible assets)

### Evidence

- Criterion 1 is met: `Letflow.NotificationTemplates.Registry` carries the key
  `asset_expiry_reminder` with the placeholders `asset_name`, `asset_code`, `expiry_date`,
  `responsible_name`, `tenant_name`
  (`lib/letflow/notification_templates/registry.ex`, lines 89 to 90), a subject and a body that use them
  (lines 108 to 110), and the Russian and the Kazakh text (lines 92 to 107).
- Criterion 2 is met: `Letflow.Modules.Catalog.reminder_function/1`
  (`lib/letflow/modules/catalog.ex`, line 587) resolves the manifest key and skips and logs an entry
  whose module is neither the declaring module nor one under its namespace, or whose function is
  not exported with arity 2 (`catalog.ex`, line 615 to 637); `Letflow.Scheduler.ModuleReminderSweep`
  calls the declared function of the modules installed and **active** in the tenant schema
  (`lib/letflow/scheduler/module_reminder_sweep.ex`, lines 88 to 97) with that tenant's prefix and the
  sweep's clock (`lib/letflow/scheduler/module_reminder_sweep.ex`, line 103), at most once per hour (lines 44 and 52 to 58), and a raising function is
  logged and does not stop the sweep or the next tenant (lines 102 to 114). The Poller runs it
  (`lib/letflow/scheduler/poller.ex`, lines 617 to 621) and names no module file.
- Criterion 3 is met on the substance: the due window is `today .. today + lead`, inclusive at
  both ends (`lib/letflow/modules/assets/reminders.ex`, lines 112 to 126); the recipient is the Letflow
  user of the material responsible employee, which is the to side of the latest posted, not
  reversed commission, change or hand over
  (`lib/letflow/modules/assets/responsible.ex`, lines 66 to 122); an employee without a `user_id` sends
  nothing (`reminders.ex`, line 134); the values are the five placeholders (`reminders.ex`, line 173 to 181).
- Criterion 4 is met: the flag is off by default (`reminders.ex`, line 55;
  `config/config.exs` and `config/test.exs` carry `:asset_notifications_enabled`); a delivery row
  stops a second mail (`reminders.ex`, lines 152 to 157); a renewed date sends again (the trigger ref
  carries the date, `reminders.ex`, line 161 to 171); nothing raises (`reminders.ex`, lines 106 to 110); the
  cross-tenant test is `R-ISO-1` (`test/letflow/modules/assets/reminders_test.exs`, line 189).
- Criterion 5 is met on the pins: the settings schema carries `expiry_reminder_days` (integer,
  minimum 1) beside the currency (`lib/letflow/modules/assets/assets.ex`, line 354); the lead time
  reads it, then the key it had before, then 30 days
  (`lib/letflow/modules/assets/settings.ex`, line 76 to 89); the assets module version is
  `lib/letflow/modules/assets/assets.ex`, line 342 (`0.38.0`; the requirement's "one minor step above
  origin/main at implement time" is its writing-time figure, PR #3966 bumped it to 0.3.0).
- Criterion 5's gate is met by the merged PR #3966, which quotes a SECURITY-REVIEWER PASS line
  with its evidence. PR #6170, the second half of the change, carries `SECURITY-REVIEWER: N/A`
  with the reason that the change lane's `sensitive_scope` step reports no `[sensitive]` paths
  configured; the reviewer read the change against INV-1 and INV-8 itself. That is the sentence
  the sync note names as the only thing missing.

### Findings

- **F-754-1 (minor): criterion 3 names `Letflow.Notifications.start_delivery/5`; the code calls
  `Letflow.Notifications.deliver/6`.** The sweep calls the synchronous `deliver/6`
  (`lib/letflow/modules/assets/reminders.ex`, lines 135 to 142) instead of the asynchronous
  `start_delivery/5` (`lib/letflow/notifications.ex`, line 124 to 139), and the module's own doc gives
  the reason: "`start_delivery/5` is async and could double send" (`reminders.ex`, line 18 to 20). The
  substance of the criterion (exactly one delivery per due card, and the delivery row exists
  before the next candidate) holds better this way, and the reason is sound; but the criterion's
  words name a function the code does not call, so the criterion and the code disagree as
  written.
  **Fixed by T-5687 on 2027-01-02:** criterion 3 of REQ-754 is amended to the tree: the sweep calls the synchronous `Letflow.Notifications.deliver/6`, and the module's own doc gives the reason.
- **F-754-2 (minor): the trigger ref is not the UUIDv5 the requirement names.** The requirement
  says "the `trigger_ref` is a name-based UUID (RFC 9562 version 5) of the card id and the
  `valid_until` text". The code derives a SHA-256 hash and writes it as a UUID with the **version
  4** nibble (`lib/letflow/modules/assets/reminders.ex`, line 161 to 171: `<<a::48, 4::4, b::12, 2::2,
  c::62>>`). The value is deterministic and unique per card and date, so the dedupe works, but a
  consumer that reads the UUID's version field sees a random UUID. The platform's own UUIDv5
  construction writes the version 5 nibble
  (`lib/letflow/engine/lua/script_host.ex`, lines 154 to 157), and decision 0053 F12 asks for a UUIDv5
  (`docs/migration/decisions/0053-tenant-scripted-rules.md`, line 111).
  **Fixed by T-5687 on 2027-01-02:** the dedupe paragraph of the description of REQ-754 is amended to the tree: the trigger ref is a deterministic id, written in the UUID form with the version 4 nibble.
- **Note (read, not a defect):** the sweep is guarded by the module's own flag and install check
  (`reminders.ex`, lines 66 to 73), and two nodes sweeping one tenant at the same instant are not
  guarded — the module's doc says so (`reminders.ex`, lines 19 to 20). The requirement's own assumption
  is one sweep per hour per tenant, which the Poller owns.

## What was written into the register

`docs/requirements.yaml` carries one comment line under each of the five requirements, naming
this file, the verdict and what is left. No status was flipped: every requirement has a finding
above, and the two decision records are still PROPOSED and unratified. No decision record was
edited, this review fixed no finding, and no run-history event was appended. A finding closed
later carries its own "Fixed by" note above (F-606-2 was closed by T-5686 on 2027-01-02).
