# Per-tenant binding of a module process: a tenant's own copy replaces the module's standard process for that tenant

T-4391, 10 Dec 2026. DESIGN ONLY: docs, no product code. Answers D-221 Q1 with the PM's decision of 10 Dec 2026: **OPTION 1** of the T-3386 analysis (team repo `docs/tenant-copy-of-module-process.md`): a per-tenant BINDING `standard key -> the tenant's chosen definition` (D-180's own shape, product `docs/migration/decisions/0094-platform-call-authority.md:102-111`). Option 2 (shadow the fixed name) and option 3 (a tenant setting read by the module screens) are NOT chosen. The owner's note: tenants need their own business logic for the same step. The build is a core change under D-253. No encryption, masking or new security gate (D-277): the rules that exist stay (signed activator, entry permission, module-only start fence).

Evidence base: product `origin/main` at the merge base of this branch, read with `git show origin/main:<path>` (no clone). Every `file:line` below was opened on that revision; the line numbers age, the function names are the pointer.

Practice followed (D-251/D-252): the binding is the same shape as the per-module approval route (T-4219, `approval_routes`, `PUT /approval-routes/:module`) and the four-eyes switch (`approval_rule_settings`): a small tenant-schema table, one row per key, written by the tenant administrator only. Sources: (1) the registry/override pattern of Fowler, *Patterns of Enterprise Application Architecture* (Registry; Plugin), 2002; (2) ISO 9001:2015 clause 7.5.3 (control of documented information: a controlled copy names the version it was made from). Both cited from memory, UNVERIFIED against the printed text.

CORE (as in the books): one active standard process per module key; a tenant may bind its own definition per key; a running case keeps the version it started with. TENANT CUSTOMIZATION: the copy itself (graph, forms, approvers). Upgrade-safe: the binding, because it names a row by id, not a graph by content. Deviation flagged to the owner: none needed in a tenant; the binding table and the start lookup are a core extension point (reason: the module's start code is core and cannot be customised from a tenant).

## 1. The binding row (tenant schema)

Table `process_definition_bindings`, one row per standard key, in the TENANT schema (INV-1: the schema is the boundary; no `tenant_id` column, decision 0006 D2). Created empty in every schema; no existing process changes behaviour; no row = the module's own stamped definition runs, exactly as today.

| Column | Type | Rule |
|---|---|---|
| `id` | uuid PK | |
| `standard_key` | text NOT NULL, 1..255 | the module's fixed process name, for example `stock_receipt`; must be in the closed list of the module's own keys (section 3) |
| `definition_id` | uuid NOT NULL, FK to `process_definitions(id)` ON DELETE RESTRICT | the tenant's chosen copy; a tenant row, never another tenant's (the schema holds only its own rows) |
| `based_on_key` | text NOT NULL | equals `standard_key` (kept so the report can show lineage without a join) |
| `based_on_version` | integer NOT NULL | version of the standard the copy was made from (the stale-copy notice compares it) |
| `changed_by` | uuid NOT NULL | actor |
| `changed_at`, `inserted_at`, `updated_at` | timestamptz NOT NULL | |
| `reason` | text NOT NULL | same rule as `approval_rule_settings.reason` |

Unique key: `UNIQUE (standard_key)` (index `process_definition_bindings_key_index`): one bound copy per standard key.

Who writes: the TENANT_ADMIN only, through a NEW route-level permission `:ProcessBindingsManage`, built exactly like `:ApprovalRoutesManage` (T-4219; `lib/letflow/api/authorization.ex` moduledoc entry; tenant-wide scope via `Letflow.Api.Scope.require_tenant_wide/2`; explicit `false` clause keeps the platform tenant's PLATFORM_ADMIN out; not in `grantable/0`). This is not a new gate: it is the existing pattern. Alternative if the owner prefers no new atom: reuse `:DefinitionsActivate` (a definition editor who may activate may then bind); NOT chosen, because the binding changes which process posts stock and that belongs to the administrator. Reading the bindings: same permission.

Change log: one `Audit.append_multi` entry in the same transaction as the write (the way `Letflow.ApprovalRules` does it, `lib/letflow/approval_rules.ex:219`): kind `process_binding_changed`, fields `standard_key`, `from_definition_id` (nil on first bind), `to_definition_id` (nil on unbind), `reason`, actor. The row itself keeps only the latest values; history is the audit log. Unbind = DELETE of the row plus the audit entry.

Migration (tenant-scoped, `if prefix() do` guard mandatory, registered in the `Letflow.TenantProvisioning` manifest, shape of `priv/repo/migrations/20261115200001_create_approval_rule_settings.exs`): `priv/repo/migrations/20261210100001_create_process_definition_bindings.exs`, module `Letflow.Repo.Migrations.CreateProcessDefinitionBindings` (version to be re-taken at build time from `ls priv/repo/migrations | tail`; the name holds no ledger table name). Pins it moves: the tenant table list `@expected_tenant_tables` in `test/support/tenant_fixture.ex` and its count in `tenant_fixture_test.exs`; the `Enum.at(tenant_scoped_migrations(), -N)` pins (run `test/letflow/migrations/`).

## 2. The name lookup at start

Today every module starts a definition by its FIXED NAME. Places read on main:

| Module | Place | What it does with the name |
|---|---|---|
| stock | `Letflow.Modules.Stock.Documents.Posting.start/8` -> `attempt/9`, `lib/letflow/modules/stock/documents/posting.ex:501-519` | builds `definition_name: name`, calls `Engine.create/2` with `module_start: true` |
| stock | `Posting.ensure_active/3` (`:122`), `ensure_composite_active/2` (`:357`), callers `count_posting.ex:164`, `documents.ex:1285`, `posting.ex:736` (`active/3`) | checks the active row of the name is stock-stamped, or activates the stamped draft |
| stock | `Posting.instance_count/3` (`:545`) and `definition_ids/2` (`:535`); name lists at `posting.ex:857,985,1091,1216,1304` and `documents.ex:757` (`workbook_pending_reverses/2`) | find the instances / pending post tasks of a document by the ids of rows named `name` AND owned by `stock` |
| assets | `Letflow.Modules.Assets.Documents.Posting.ensure_active/3` (`posting.ex:77`), `attempt/8` (`:355-368`), `instance_count/3` (`:394`), `definition_ids/2` (`:384`); `Withdraw.definition_ids/2` (`withdraw.ex:166`, used at `:128,145`) | same three duties |
| maintenance | `Letflow.Modules.Maintenance.Orders.ensure_active/2` (`orders.ex:389`), `start_instance/5` (`:349-368`) with the module attribute `@definition` | one fixed name |
| engine | `Letflow.Engine.resolve_definition/2` (`engine.ex:935-940`) | `definition_name` -> `Definitions.get_active_by_name/2`; `definition_id` -> `get_by_id/2`; both then run `gate_definition/2` (uninstalled owner, module-only start, start permission) |
| engine | `Letflow.Engine.SubProcess.resolve_child_definition/2` (`sub_process.ex:928`) | a SUB_PROCESS child is found by the name written in the graph |

Rule of the new lookup (decided here): **the module's start code resolves the key to a definition id first, then starts BY ID.** One new function `Letflow.Definitions.Bindings.resolve(prefix, standard_key) :: {:bound, %ProcessDefinition{}} | :standard`: reads the row of the key, loads the definition, returns `:standard` when there is no row or the copy is not `:active` and eligible (section 3), never raises. A bound row whose copy was deactivated does NOT silently fall back (that would run the standard while the tenant thinks its copy runs): `resolve/2` answers `{:error, :bound_definition_not_active}` and the module answers 409 `definition_not_active` (existing code and text). Fall back to the module's own stamped row only when there is no binding row at all.

The module then passes `definition_id: copy.id` instead of `definition_name:` to `Engine.create/2` (the `resolve_definition(%{definition_id: ...})` clause exists); `module_start: true` stays, so the module-only fence still applies.

Instance bookkeeping must follow the copy, or a bound document loses its tasks and retries: `definition_ids/2` of stock and assets returns the stamped ids of the name PLUS the bound copy's id (one function, `Bindings.ids_for(prefix, standard_key)`); `workbook_pending_reverses/2` and the three name-list scans (`posting.ex:857,985,1091`) read through it. Missing this is the main silent failure: the posting would start on the copy but the document screen would not find its pending task.

Composite children are out of this slice: a SUB_PROCESS child is found by the name in the graph (`resolve_child_definition/2`) and keeps resolving the standard child. A binding of `stock_receive_inspect` therefore binds the PARENT only; the children stay standard. Recorded as a limit on the screen text (section 6) and as an open item for the owner (section 9).

## 3. What `ensure_locked` accepts for a bound copy

`Posting.ensure_locked/3` (`stock/documents/posting.ex:137`) today accepts an active row only if `stock_stamped?/1` (`:213`: owner module `stock` AND graph hash equals the stamp's body hash); otherwise it rolls back `:foreign_definition`. Maintenance (`orders.ex:429` `stamped?/1`) and assets (`assets_stamped?/1`) do the same.

New, one shared function `Letflow.Definitions.Bindings.eligible?(row, standard_key, prefix) :: boolean` that the three modules call in addition to their stamp test. A bound copy is accepted when ALL hold, and none of the existing fences moves:
1. a binding row of this tenant names exactly this row for exactly this `standard_key` (so a stray copy never runs);
2. the row is `:active`, in this tenant, `based_on_key` equals the key;
3. every node that calls module code is either (a) a `module_call` node (authority = the signed activator plus the entry permission, checked at activation by `lib/letflow/definitions/module_calls.ex:254-283` and at every run by `lib/letflow/engine/module_step.ex:97-121`), or (b) a `module_writes` node IDENTICAL to the standard's node of the same id (compared by node hash against the standard's stamped graph, the "locked node" rule of T-2611 section 3). A copy that edits or adds a `module_writes` line is refused at BINDING time with 422 `locked_node_changed`;
4. the signed activator stays: a copy is activated by a user who holds `DefinitionsActivate` and `EntitiesRecordsWrite` (`Posting.activator?/1`, `posting.ex:208`), and the entry permission stays;
5. the module-only start fence stays: `Engine.gate_module_only_start/2` (`engine.ex:~985`) refuses a public start of the copy, because the copy still carries `module_writes`/`module_call`, so only module code (`module_start: true`) starts it.

Where the stamp itself is concerned: a copy has NO stamp and gets none (the stamp means "shipped by the module and reviewed in code"). `ModuleWrites` (`lib/letflow/definitions/module_writes.ex:17-35`) therefore still refuses a copy's `module_writes` lines at activation with `:module_write_stamp_missing`. Consequence and the one core change in activation: when the definition being activated is named in a binding row for that key and passes rule 3(b), the check treats its locked nodes as the module's own: `Definitions.check_entity_writes/3` asks `Bindings.locked_nodes_match?(row, prefix)` before emitting `:module_write_stamp_missing`. An unbound copy, or a copy with a changed locked node, is refused exactly as today. Order of work for a tenant: copy as draft -> edit only the unlocked nodes -> bind (the bind route checks rule 3 on the DRAFT) -> activate -> the binding takes effect at the next start.

Approval path (the open hole named in T-3386 section 4, D-204 record): a copy that drops the second person is accepted by nothing today because no fence exists. Under the owner's D-277 no new security gate is built here: the locked-node rule keeps the posting nodes identical, and the four-eyes switch stays what the administrator already sets in `approval_rule_settings`, keyed by (definition name, node id): a copy has a different name, so its steps start with the tenant default. Flagged for the owner (section 9).

## 4. What the module's upgrade does with a bound copy

- The copy stays INVISIBLE to the plan and the seed step: `UpgradePlan.process_rows/3` (`lib/letflow/modules/upgrade_plan.ex:593-600`) lists only rows with `owner_module == module_id`; the seed step (`lib/letflow/modules/ensure_seeds.ex:330-352`) the same. The module's new version proceeds untouched.
- Running instances are untouched: each runs its own snapshot taken at start (`lib/letflow/engine.ex:~1096`).
- The upgrade report MUST show the binding, so the two do not drift apart silently. `UpgradePlan.plan/3` (`upgrade_plan.ex:68`) adds to the report map (`:220` `"process_definitions"`) a new list `"bound_copies"`: per binding of this module's keys, `{standard_key, definition_id, based_on_version, standard_version_in_this_upgrade, stale: based_on_version < standard_version}`. The report is informational: a stale copy does not block the upgrade and does not change the binding. The tenant administrator sees it on the module screen (section 6).
- A bound copy has no stamp, so it gains nothing from `accepted_manifest_hashes` (`lib/letflow/module_upgrade/apply.ex:307-311`): it follows the tenant's installed module and is refused while the tenant's module is behind the build (409 `module_upgrade_required`, `lib/letflow/engine/module_step.ex:196`). Known and accepted; the module screen says so.
- A module UNINSTALL: `Bindings` rows of that module's keys are deleted by the uninstall step (the copy stays as an ordinary definition). The existing `gate_uninstalled_owner/2` does not cover a copy (no owner), so the explicit delete is needed.

## 5. The EXACT FUNCTION LIST of the build (core change, D-253)

| # | Module.function/arity | File | Change |
|---|---|---|---|
| 1 | migration `Letflow.Repo.Migrations.CreateProcessDefinitionBindings` (`up/0`, `down/0`) | `priv/repo/migrations/20261210100001_create_process_definition_bindings.exs` + manifest row in `lib/letflow/tenant_provisioning.ex` (near `:1389`) | NEW table of section 1 |
| 2 | `Letflow.Definitions.ProcessDefinitionBinding` (Ecto schema, `changeset/2`) | `lib/letflow/definitions/process_definition_binding.ex` | NEW |
| 3 | `Letflow.Definitions.Bindings.resolve/2`, `ids_for/2`, `eligible?/3`, `locked_nodes_match?/2`, `bind/4`, `unbind/3`, `list/1` | `lib/letflow/definitions/bindings.ex` | NEW; `bind/4` and `unbind/3` write the row and the audit entry in one `Ecto.Multi` |
| 4 | `Letflow.Routers.ProcessBindings` (`GET /process-bindings`, `PUT /process-bindings/:standard_key`, `DELETE /process-bindings/:standard_key`) | `lib/letflow/routers/process_bindings.ex`; mount in `Letflow.Plugs.ApiPipeline` | NEW; every handler guards `is_map(body)` (INV-8); 404 for a key not in a module's list (INV-5); 422 `locked_node_changed`, `copy_not_of_this_key`, `invalid_reason` |
| 5 | permission atom `:ProcessBindingsManage` | `lib/letflow/api/authorization.ex` | NEW, shape of `:ApprovalRoutesManage`; then `mix letflow.permission_matrix --write` |
| 6 | `Letflow.Modules.Stock.Documents.Posting.attempt/9`, `ensure_active/3`, `ensure_locked/3`, `definition_ids/2`, `instance_count/3`, and the scans at `posting.ex:857,985,1091` | `lib/letflow/modules/stock/documents/posting.ex` | resolve the key first; start by `definition_id`; accept a bound copy through `Bindings.eligible?/3`; ids include the copy |
| 7 | `Letflow.Modules.Stock.CountPosting` (`count_posting.ex:164`) and `Letflow.Modules.Stock.Documents.workbook_pending_reverses/2` (`documents.ex:757`) | stock | read ids through `Bindings.ids_for/2` |
| 8 | `Letflow.Modules.Assets.Documents.Posting.ensure_active/3`, `attempt/8`, `definition_ids/2`, `instance_count/3`; `Withdraw.definition_ids/2` | `lib/letflow/modules/assets/documents/posting.ex`, `withdraw.ex` | same as 6 |
| 9 | `Letflow.Modules.Maintenance.Orders.ensure_active/2`, `start_instance/5` | `lib/letflow/modules/maintenance/orders.ex` | key = the `@definition` attribute; same as 6 |
| 10 | `Letflow.Definitions.check_entity_writes/3` / `ModuleWrites` violation for `:module_write_stamp_missing` | `lib/letflow/definitions.ex`, `lib/letflow/definitions/module_writes.ex` | consult `Bindings.locked_nodes_match?/2` before refusing a bound copy's locked nodes |
| 11 | `Letflow.Modules.UpgradePlan.plan/3` | `lib/letflow/modules/upgrade_plan.ex:68,220` | add `"bound_copies"` to the report |
| 12 | module uninstall step | the module uninstall path (read at build time; not opened in this design) | delete the bindings of the module's keys |
| 13 | web: `web/src/api/processBindings.ts`, `web/src/hooks/useProcessBindings.ts` (the query lives in a hook, guard `missing-query-state-boundary`), the definition screen block, the module screen strip | `web/src/pages/definitions/DefinitionEditorPage.tsx`, `DefinitionListPage.tsx`, the stock/assets/maintenance module pages | section 6; catalog strings en/ru/kk; the shot matrix |
| UNCHANGED | `Letflow.Engine.resolve_definition/2`, `gate_definition/2`, `gate_module_only_start/2`, `SubProcess.resolve_child_definition/2`, `Definitions.get_active_by_name/2` | | read, not changed: the module passes an id |

Pins that move (grep at build time, from the T-4219 precedent): `length(snapshot)` and route-count pins, `tenant_wide_default_routes.txt`, `@named_routes`, `effective.golden`, the tenant-auditor refused-set literal, `permission_matrix_test`, `roles.md` parity if listed, `scope_all_scan` only if `Compiler.compile(..., :all)` is used (not planned). Not mapped by `lf.sh test`: run them by hand.

## 6. The screens

- Definition screen (`DefinitionEditorPage`, copy button "Copy as draft" in `DefinitionListPage.tsx:145-157,295-296` exists): for a draft or active copy of a module-shipped process, a block "Use this copy for: <module process>" with the choice "the standard / this copy", a reason box, and a Save. Locked nodes are drawn read-only (T-2611 section 3). The copy's header shows "based on <key> version Y".
- Definition list: for a module-shipped process the row shows which one runs ("the standard" / "my copy").
- Module screen (stock documents, assets, maintenance): a strip above the document actions, only for the tenant administrator: "This tenant runs its own copy of <process>" with the name of the copy, the standard version it was based on, a stale notice when the module's standard is newer, and a "Go back to the standard" button (DELETE of the binding; the copy stays in the list). Nothing else on the module screens changes for other users.
- Every label comes from the i18n catalog; none is written in this page. The label list and the shot matrix (1440/390, light/dark, en/ru/kk) belong to the web build task.

## 7. Browser scenario outline (D-275)

File to write in the BA task after the build: `test/uat/browser/BP-PLATFORM-54-process-binding-ui.json` (format `docs/bp/uat-browser-scenario-format.md`). Actors: the tenant administrator of the QA tenant (TENANT_ADMIN) and the storekeeper (posts the receipt). Test data (made-up, created by API steps, removed in cleanup): a receipt document with one made-up item line (item, place and quantity taken from the Items and Locations lists read at run time; the quantity compared with the balance read before, not an absolute number); a copy named by the server from the standard `stock_receipt`.
1. API setup: read the balance of the item at the place; read the bindings (expect none).
2. Admin opens Definitions, copies `stock_receipt` as a draft; opens the copy, leaves locked nodes untouched, changes only one unlocked node (for example the approver label); saves.
3. Admin activates the copy; chooses "this copy" in the binding block with a reason; saves; expects the list row to show "my copy".
4. Storekeeper issues the receipt document; expects the posting task to appear in My Tasks addressed to the administrator role; the administrator claims and completes it; the balance changes by the quantity.
5. Admin opens the stock module screen; expects the strip "runs its own copy" and the copy's name.
6. Refusal step (one per group): an actor without the permission (the storekeeper) sends the bind request: refused, same answer as for an unknown key, nothing changed. A second refusal: binding a copy whose locked node was edited: 422 `locked_node_changed`.
7. Admin presses "Go back to the standard"; starts a second receipt; the task is created from the standard definition (the instance's definition id is the stamped row's).
8. Cleanup: unbind, deactivate and delete the copy, reverse or cancel the test receipts the way the stock scenarios do, and compare the balance with step 1.
Expected values come from the run, never fixed. Blocked until the build tasks of section 8 merge.

## 8. Order of the build tasks (each its own task; the later waits `after` the earlier)

1. B1 migration + schema + `Bindings` (functions 1-3) + permission atom and matrix (5): back end, no behaviour change (no row = standard). Tests: unique key, FK restrict, INV-1 negative test, pins.
2. B2 routes (4) + audit entry + cross-tenant negative test (INV-10: the route takes a key, not a tenant id, but the test proves the schema scope).
3. B3 activation: `locked_nodes_match?/2` and the check in function 10, with a red-proof for `:module_write_stamp_missing` on an unbound copy staying.
4. B4 stock start (6, 7), with the instance bookkeeping tests (pending task found for a bound document; retry idempotency). Stock first: it has the heaviest start code and the QA data.
5. B5 assets (8) and B6 maintenance (9): independent of each other, `after` B4 only for the shared helper shape.
6. B7 upgrade report (11) and uninstall (12).
7. B8 web: definition block, list column, module strip (13), shots.
8. B9 browser scenario of section 7 and the BP row flips from planned to implemented.
Serial, not parallel: B1, B3 and B5/B6 touch pinned permission and route counts and migration versions (collide at the same ~15 spots).

## 9. Open items for the owner (not decided here)

- Composite children (`stock_receive_inspect` -> `stock_receipt`, `stock_writeoff`) stay standard in this slice (section 2).
- A copy has no approval-path fence (D-277: no new gate). The tenant default of four-eyes applies to the copy's steps because the switch is keyed by definition name.
- A bound copy follows the tenant's installed module version, not `accepted_manifest_hashes` (section 4).
- `:ProcessBindingsManage` as a new atom versus reusing `:DefinitionsActivate` (section 1).

## 10. What was not read

Not run: no code ran, every statement is read from `origin/main`. Not opened: the module uninstall path (function 12), `lib/letflow/engine.ex` line ~1096 (snapshot at start, quoted from the T-3386 page), the web module pages that will carry the strip, `Withdraw` beyond its `definition_ids/2` callers. The D-180 wording is quoted through the product's record 0094, the portfolio's own file is outside this repository.
