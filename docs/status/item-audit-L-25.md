# Item audit L-25 — "Org-scoped role grants: enforcement (decision 0051 stages 2c-2f)"

**The item.** L-25 of the Letflow dashboard (the items table of the team's state database, read
with `team.py item list`): "Org-scoped role grants: enforcement (decision 0051 stages 2c-2f)", the
state the dashboard gives it `designed` (the task's wording: `designed`).

**The outcome audited.** "A user who is granted only some units sees only those units' data; a
function manager sees a set of units; reference data stays tenant-wide".

**Read at.** The product's `origin/main` = `8e39d680d` (2 January 2027) — the tree this branch holds
after the merge of the trunk and the tree this page ships with. Every part below is read in the code
of that tree, in the screens, in the business-process map and in the requirement file; nothing is
taken from the dashboard's own state or from the wording of a document. The trunk moved under this
page twice while it was written (2b9ed01bd to d5af685ab, and d5af685ab to 8e39d680d). The first
movement touches the web tree (the screens of the instance detail, their unit tests, the harness
fixtures and four web e2e specs), `docs/assets/i18n-gaps.md`, the two spec files
`test/specs/REQ-392.md` and `test/specs/REQ-399.md` and two UAT scenario files, and none of the
files this page cites. The second movement adds three sibling audit pages, amends decision 0067 (a
record this page does not cite) and amends `docs/requirements.yaml` — the one file this page cites
that the movement touches: the eleven requirement entries named above were re-read at that revision
and their statuses hold (ten are `done`, `REQ-527` is the only one that is not). Every claim below
was therefore re-read at `8e39d680d` and holds there.

**Sources used.** `docs/requirements.yaml` (REQ-496, REQ-497, REQ-517, REQ-518, REQ-519, REQ-525,
REQ-526, REQ-527, REQ-531, REQ-532, REQ-635), `docs/bp/tenant-admin.json` (BP-TENANT-ADMIN-11,
BP-TENANT-ADMIN-12, BP-TENANT-ADMIN-36), `docs/roles.md`, `docs/runbooks/scope-enforcement-on.md`,
`docs/migration/decisions/0051-org-scoped-role-grants-and-enforcement.md` and
`docs/migration/decisions/0076-master-data-layer.md`, the module manifests under
`lib/letflow/modules/`, and the screens under `web/src`.

**The vocabulary of the table.** `built` — the code is on the trunk, and a user of a tenant stored
`on` meets it. `built, not reachable` — the code is on the trunk but no tenant runs it, so no user
meets it. `NOT built` — the code or the screen is missing.

## The parts of the outcome

| # | Part of the outcome | State | Evidence |
|---|---|---|---|
| 1 | A role can be granted on some units only, and the grant is kept | built | The table is tenant-scoped (`priv/repo/migrations/20261015025331_create_role_scope_grants.exs`); the writer is `lib/letflow/identity/role_scope_grants.ex::insert_scoped` (and `insert_tenant_wide`, `delete_row!`); the router is `lib/letflow/routers/tenant_role_scope_grants.ex::Letflow.Routers.TenantRoleScopeGrants` and its four routes are POST and GET `/api/v1/tenant/role-scope-grants`, POST `/api/v1/tenant/role-scope-grants/make-tenant-wide` and DELETE `/api/v1/tenant/role-scope-grants/:id`. A scoped row names a node of the organisation tree, and the tree itself is the core-owned projection `lib/letflow/scope_node_paths.ex::write` (REQ-496, GH #2530). The map row is BP-TENANT-ADMIN-11 (state `implemented`). |
| 2 | The grant is enforced at request time, and a principal who holds the role only through a scoped grant is narrowed by it | built | One place decides: `lib/letflow/api/scope.ex::allowed?/3` (the closed set of six deny reasons is `lib/letflow/api/scope.ex::deny_reasons`). The coarse role check stays unchanged and the scope check is a database read per request (`lib/letflow/plugs/auth_pipeline.ex` stores the grants in the request context; `lib/letflow/api/scope.ex::load_grants`). The plug that applies the route class is `lib/letflow/api/scope/enforce.ex::check`, called by `lib/letflow/plugs/authorize.ex`. |
| 3 | The record data path is filtered: a scoped caller sees the rows of its own subtree and no other | built | The allowed node set is a REQUIRED argument of the compiler — `lib/letflow/entities/query/compiler.ex::compile/3` and `::compile_aggregate/3` (no default arity, decision 0051 D6) — and the predicate is ANDed into the outermost WHERE, so counts, totals and the cursor see only the scoped rows. The list, aggregate and export routes carry the class `:filter` (`lib/letflow/routers/entities.ex::Letflow.Routers.Entities`: POST `/api/v1/entities/query`, POST `/api/v1/entities/query/aggregate`, POST `/api/v1/entities/records/:entity_type/export`). |
| 4 | A record outside the scope is indistinguishable from a record that does not exist | built | One scoped lookup, the scope predicate inside it: `lib/letflow/entities/scoped_lookup.ex::fetch_in_scope` (decision 0051 D7). The by-id reads carry the class `{:resolver, _}` (`lib/letflow/routers/entities.ex` declares
`{:resolver, {Letflow.Entities.ScopeResolver, :record_scope}}`, the resolver is
`lib/letflow/entities/scope_resolver.ex::record_scope/1`); the out-of-scope and the nonexistent id
answer the same 404. The write plane checks the old AND the new value (`lib/letflow/entities/write_scope.ex::new`, `lib/letflow/entities/scoped_writes.ex`), and a bulk update or an import is all-or-nothing with one generic batch error. |
| 5 | The tasks of the subtree are the worker's own (the approver rule F1) | built | The scope node of a task is its instance's own node, copied at task creation (`lib/letflow/engine/task_activation.ex::insert_task_row`, migration `priv/repo/migrations/20261019200001_add_scope_node_id_to_tasks.exs`; the backfill of the existing rows is `priv/repo/migrations/20261024200001_backfill_tasks_scope_node_id.exs`, REQ-532). The resolver is `lib/letflow/tasks/scope_resolver.ex::task_scope`; the list and the by-id routes carry `:filter` and `{:resolver, _}` (`lib/letflow/routers/tasks.ex::Letflow.Routers.Tasks`: GET `/api/v1/tasks`, GET `/api/v1/tasks/:id`). The rule is written down for the reader of the role charter in `docs/roles.md` ("Known limitation: scoped approvers (stage 2)"). |
| 6 | A function manager sees a set of units | built | The effective scope of a role is the union of the nodes of its scoped rows (`lib/letflow/api/scope.ex::effective_from_rows`), expanded to the live descendants of every root (`lib/letflow/api/scope.ex::allowed_set/2`, `lib/letflow/scope_node_paths.ex::descendants_of/2`). A manager of units in several branches therefore needs one group with one row per unit — the form decision 0051's amendment of 2026-10-31 (A2) rules. A NAMED scope set (a reusable set object) is not built and needs its own amendment of D1; the outcome's "a set of units" does not ask for it. |
| 7 | Reference data stays tenant-wide | built | A module declares a master type `:tenant_wide` in its manifest and the compiler adds no predicate for it (`lib/letflow/entities/scope_declaration.ex::for_type`, the plan `:open` in `lib/letflow/entities/query/compiler.ex::binding_scope_kind`). The declarations of the tree: `catalog_item`, `catalog_uom`, `catalog_counterparty`, `catalog_lot`, `catalog_uom_conversion` (`lib/letflow/modules/catalog_items/catalog_items.ex::Letflow.Modules.CatalogItems`), `code_tag`, `code_assignment`, `code_value_change` (`lib/letflow/modules/codes/codes.ex::Letflow.Modules.Codes`), `org_legal_entity`, `org_site`, `org_unit` (`lib/letflow/modules/org/org.ex::Letflow.Modules.Org`), `location_node` (`lib/letflow/modules/locations/locations.ex::Letflow.Modules.Locations`), the classes, meters and plans of maintenance (`lib/letflow/modules/maintenance/maintenance.ex::Letflow.Modules.Maintenance`), the types of HR (`lib/letflow/modules/hr/hr.ex::Letflow.Modules.Hr`) and of MES (`lib/letflow/modules/mes_core/mes_core.ex::Letflow.Modules.MesCore`). Two gaps of the same class are named below. |
| 8 | Every type a module ships carries a declaration, so a scoped caller is never silently blinded | NOT built (two gaps) | The exam module declares NO scope: its 17 managed types (`exam`, `exam_section`, `exam_question_rule`, `session`, `session_answer`, `certificate` and the rest, `lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam`) are undeclared, so a scoped caller reads none of them. `org_unit_membership` is undeclared as well (`lib/letflow/modules/org/org.ex::Letflow.Modules.Org`): decision 0076's open question 5 says of it "not decided. It stays undeclared, so a scoped caller reads none." The exam state is deliberate (its routes are tenant-wide by the module's own access file, so a scoped candidate gets 403 — `docs/roles.md`, "Do not scope the CANDIDATE binding"; the file itself is named in the findings below); the membership state is an open question of the owner. |
| 9 | The instance behind the task is part of the unit's data | NOT built | The instance DOES carry a scope node: `instance_projections.scope_node_id` (migration `priv/repo/migrations/20261024100001_add_scope_node_id_to_instance_projections.exs`), set once at instance start (`lib/letflow/engine.ex::create/2` carries `scope_node_id` in its attrs,
`lib/letflow/routers/instances.ex::Letflow.Routers.Instances`: POST `/api/v1/instances` takes the optional `scope_node_id`). But no instance route consults it: not one route of `lib/letflow/routers/instances.ex` carries a `:filter` or a `{:resolver, _}` class — the two attachment-link routes declare `scope: :tenant_wide` outright (REQ-517 2b) and the other fifteen are default-sourced, and the default is the fail-closed `:tenant_wide` (`lib/letflow/api/route_scope.ex`, "otherwise the fail-closed default `:tenant_wide`") — so a scoped caller gets the uniform 403 on all of them (`lib/letflow/api/scope/enforce.ex::check`, step 4). The design record that decides the split is written (`lib/letflow/design/req527-instance-scope.md`) but its requirement is still `in_progress` and the design files no implementation requirement ("none filed here"). |
| 10 | A user meets the outcome: a tenant runs the enforcement | NOT built (no tenant runs it) | The mode is per tenant and defaults to `off` (`priv/repo/migrations/20261015025332_add_scope_enforcement_to_tenants.exs`); the switch is `lib/letflow/routers/tenant_scope_enforcement.ex::Letflow.Routers.TenantScopeEnforcement` (PUT `/api/v1/tenant/scope-enforcement`), the gate is `lib/letflow/scope_enforcement/on_gate.ex::evaluate/3` and the change is `lib/letflow/scope_enforcement.ex::flip/4`. `on` is reached only from `shadow`, and the shadow window asks for `:scope_shadow_min_days` (7) and `:scope_shadow_min_requests` (100) (`lib/letflow/scope_enforcement/shadow_window.ex::evaluate/3`). The product's own runbook states that no tenant is set to `on` until the supervisor says so and that a pilot may be flipped only after REQ-525..REQ-527 and the task scope writer exist (`docs/runbooks/scope-enforcement-on.md`; the task scope writer is delivered by REQ-532, REQ-527 is not). The map row of the switch is BP-TENANT-ADMIN-12 (state `implemented`) but the map's own scenario column is empty, and the security row BP-TENANT-ADMIN-36 (state `partial`) says why the flip is not scripted: "the transition off to on changes the enforcement mode of a shared QA tenant". The QA tenant onboarding sets the mode off (in the team's own repository, not in this one:
`project/sss-onboarding-config-list.md`, step 18). |

## The true status

**`building`.**

- It is not `designed` any more — the dashboard's own state is out of date. The stages the item
  names are on the trunk: REQ-518 (`docs/requirements.yaml`, `status: done`) carries stage 2c-i
  (the scope set as a required argument of the compiler), 2c-ii (the 404 equivalence and the
  old/new value check) and 2d (the approver rule F1); REQ-519 (`status: done`) carries stage 2e
  (the binding writers of an enforced tenant) and 2f (the flag `on` and its gate). The two
  follow-ups the stages needed are delivered too: REQ-531 (the instance scope node) and REQ-532
  (the task scope writer). The code of parts 1 to 7 above is merged.
- It is not `on_qa`: no user on QA meets the outcome. The mode is per tenant and off by default, and
  no tenant of the roster is known to run `shadow` or `on`: the runbook forbids an `on` flip without
  the owner's written approval, and the QA onboarding sets the mode off. The flip needs that written
  approval and a seven-day shadow window, and nothing the page can read shows either having run.
  The map rows of the grant and of the switch carry no scenario, so no UAT run of the feature is
  recorded either.
- It is not `accepted`: no owner walk, no UAT scenario of the outcome (BP-TENANT-ADMIN-11 and
  BP-TENANT-ADMIN-12 have an empty `scenario`), and the security row of the switch is `partial`
  with its automation `planned`.
- It is not `in_production`: Letflow has no production deployment.
- It is not `idea` and not `designed` any more: the mechanism exists, the grant is written, the
  data path is filtered, the tasks follow the rule. What is missing is the instance plane (part
  9), the declarations of two type families (part 8) and a tenant that runs the thing (part 10).

## The slices

One slice per part that is NOT built. A slice that needs the owner (a decision only the owner can
make, a new grant, a real key or money) is marked **needs the owner** and is not buildable by the
team.

### S1 — The instance plane follows the scope

**Left over: the instance plane follows the scope (the instance behind a task is part of the unit's
data).**

*Acceptance criteria.*

1. The implementation requirement that REQ-527's design record calls for is filed and carries its
   ruling (option B, a per-route split): `lib/letflow/design/req527-instance-scope.md`, sections 3
   and 5. The requirement REQ-527 itself decides and does not build; the design files no
   implementation requirement of its own, so this is the first step of the slice.
2. A pure resolver exists: `Letflow.Instances.ScopeResolver.instance_scope/1` answers `{:node, id}`
   for an instance with a scope node and `:unresolvable` for an instance without one, mirroring
   `lib/letflow/tasks/scope_resolver.ex::task_scope`.
3. The instance read plane is scope-aware: `GET /instances` carries the class `:filter` and the
   four by-id reads (`/:id`, `/:id/history`, `/:id/timeline`, `/:id/pins`) carry
   `{:resolver, {Letflow.Instances.ScopeResolver, :instance_scope}}`; the five snapshot lines of
   `test/fixtures/route_scope/tenant_wide_default_routes/core.txt` are removed and the expected
   filter and resolver lists of `lib/letflow/api/route_scope.ex` grow accordingly.
4. A scoped caller's page and its `next_cursor` exclude the rows of the other units; an
   out-of-scope instance answers byte for byte like a nonexistent one and costs the same number of
   database queries (Ecto telemetry, no timing assertion).
5. An instance without a scope node stays invisible to a scoped caller and visible to a
   tenant-wide caller.
6. The instance write plane (`POST /instances/:id/cancel`, `POST /instances/:id/advance-timer`)
   does the scoped lookup BEFORE the body is read, and the start route names the scope node of the
   start (the start rule of the design's section 3, item 4, with its one 422 for an unknown,
   retired, out-of-scope, other-tenant or missing node).
7. The instance attachment routes follow the parent instance.
8. A cross-tenant negative test: another tenant's node or instance id through this tenant's route
   answers like an unknown id (INV-10).
9. The routes the design's census leaves tenant-wide (its rows 9, 10, 15, 16 and 17) keep their
   class and their 403, and the link pins of `test/letflow/routers/attachment_link_scope_test.exs`
   are re-pointed at a route that stays tenant-wide.

*What it needs.* Nothing from the owner: the decision and its rulings are written in the design
record, and the open owner point of that record (assigning a node to an instance that already
exists) is not part of this slice. The slice needs REQ-527 to be finished (it is still
`in_progress` in `docs/requirements.yaml`, so the decision is not ratified yet) and the
implementation requirement of criterion 1 to be filed. No new permission atom, no new grant, no
key, no money. The design record sizes the work as three layers (IR-1 read plane, IR-2 write
plane, IR-3 attachments); the operator may queue them as three tasks of this one slice.

### S2 — A tenant runs the enforcement — **needs the owner**

**Left over: a tenant runs the enforcement (a user meets the outcome) — needs the owner.**

*Acceptance criteria.*

1. A pilot tenant of the roster is moved `off` to `shadow` by an interactive, tenant-wide
   TENANT_ADMIN through `PUT /api/v1/tenant/scope-enforcement`; the audit log holds one
   `scope.enforcement_enabled` entry for the change.
2. The tenant stays in `shadow` until the window holds: at least `:scope_shadow_min_days` days
   (default 7), at least `:scope_shadow_min_requests` requests (default 100) over that window, a
   request on every counted day, and no would-deny of the reason `no_grant_rows` or
   `grants_unavailable`. `GET /api/v1/tenant/scope-enforcement/integrity` shows the same window.
3. The tenant is moved `shadow` to `on`; the gate facts hold (`bindings_without_row`,
   `org_inconsistent`, `tokens_exceed_owner`, `zero_tenant_wide_admins`,
   `shadow_evidence_insufficient` — `lib/letflow/scope_enforcement/on_gate.ex::evaluate/3`), and
   the audit log holds the second `scope.enforcement_enabled` entry.
4. A scoped user of that tenant sees only the rows of its units through the generic query and only
   the tasks of its scope; a record of another unit answers like a nonexistent one; a reference
   record is still readable; the admin plane refuses the scoped administrator.
5. The walk is recorded: the runbook of the product and the UAT record of the walk (a scenario in
   `test/uat/processes/`, a browser scenario under `test/uat/browser/` if a screen is touched).

*What it needs.* The owner and infra. The product's runbook says that no tenant is set to `on`
until the supervisor says so, that flipping a production tenant is a UAT/infra step that needs the
user's written approval, and that a pilot may be flipped only after REQ-525..REQ-527 and the task
scope writer exist (`docs/runbooks/scope-enforcement-on.md`; the task scope writer is delivered by
REQ-532, REQ-527 is not). It also needs slice S1 (the instance plane), because the same runbook
lists it as a pilot precondition. **This slice is not buildable by the team** — the flip is an
operator act and the approval is the owner's.

### S3 — `org_unit_membership` gets a scope declaration — **needs the owner**

**Left over: `org_unit_membership` gets a scope declaration (a scoped caller reads none of it
today) — needs the owner.**

*Acceptance criteria.*

1. The owner answers decision 0076's open question 5 (the file
   `docs/migration/decisions/0076-master-data-layer.md`, "Open questions (not decided by this
   record)", item 5): whether `org_unit_membership` gets a scope declaration.
2. If the answer is yes, the org module declares the type with the column that names the unit the
   membership belongs to (`lib/letflow/modules/org/org.ex::Letflow.Modules.Org`), the compiler applies the
   node predicate to it, and a scoped caller reads the memberships of its own units and none of the
   other units.
3. If the answer is no, the module's documentation says that the type stays undeclared and
   `docs/roles.md` says what a scoped caller sees (today: none).
4. A test per answer: the membership rows of another unit are not in a scoped caller's page, and
   the tenant-wide caller still reads them.

*What it needs.* The owner's decision, and nothing else: no new permission atom, no new grant, no
key, no money. The build after the decision is a manifest line and its test.

### S4 — The two statements that became false when the modules declared their scope

**Left over: the runbook and the role charter still say that no installed module declares scope —
correct the two sentences.**

*Acceptance criteria.*

1. `docs/runbooks/scope-enforcement-on.md`, item 3 of "What `on` means in production today", and
   the same sentence in `docs/roles.md` (the section of the scoped-enforcement text) are rewritten:
   the stock module declares its types since 4 November 2026
   (`lib/letflow/modules/stock/stock.ex::Letflow.Modules.Stock`), the assets module declares every
   managed type by `org_unit_id` since 5 November 2026
   (`lib/letflow/modules/assets/assets.ex::Letflow.Modules.Assets`) and the maintenance module
   since 19 November 2026
   (`lib/letflow/modules/maintenance/maintenance.ex::Letflow.Modules.Maintenance`); the sentence
   still holds for the exam module, which declares nothing.
2. The rewritten text says what a scoped caller now meets: the rows of its subtree of the declared
   types, nothing of the undeclared ones, and the reference data of the masters in full.
3. The texts are consistent with each other and with `docs/roles.md`'s other sections; no other
   place of the tree repeats the sentence (a sweep over `docs/` for the sentence).

*What it needs.* Nothing from the owner: this is a correction of a statement that became false
when the modules declared their scope. It is not a part of the outcome; it is a defect of the tree
that this audit found, and it matters because the operator who reads the runbook before flipping a
tenant is told there is no data-level scoping at all.

**Delivered (T-5811, 2 January 2027).** The slice is built: item 3 of "What `on` means in
production today" in `docs/runbooks/scope-enforcement-on.md` and in `docs/roles.md` carries the same
text and names every module that declares scope — the stock module
(`lib/letflow/modules/stock/stock.ex::Letflow.Modules.Stock`) since 4 November 2026, the assets
module (`lib/letflow/modules/assets/assets.ex::Letflow.Modules.Assets`) since 5 November 2026, the
maintenance module (`lib/letflow/modules/maintenance/maintenance.ex::Letflow.Modules.Maintenance`)
since 19 November 2026, the org module (`lib/letflow/modules/org/org.ex::Letflow.Modules.Org`) and
the locations module (`lib/letflow/modules/locations/locations.ex::Letflow.Modules.Locations`) since
2 November 2026 — together with the modules whose types are declared `:tenant_wide`
(`catalog_items`, `codes`, `hr`, `mes_core` and the master data of `org` and `locations`), and the
exam module (`lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam`), which declares nothing. The
item says what a scoped caller meets: the rows of its own subtree of the declared types, nothing of
the undeclared ones and the `:tenant_wide` types in full. The test
`test/letflow/docs/roles_on_flip_docs_test.exs` derives the declaring modules from the compiled
manifests of the production configuration, holds both documents to the same item and sweeps `docs/`
for the sentence that became false. The first module declarations of the tree came on
2 November 2026 (the locations, catalog_items, org and codes modules) — three days before the
date this audit names in its findings below.

## Findings (defects of the tree this audit found)

- **The runbook and the role charter carry a sentence that is false today.** See slice S4. The
  sentence is dated: it was written with the `on` gate (19 October 2026), before the first module
  declared its scope (5 November 2026).
- **No screen exists for the grant, the declaration or the switch.** The routes are there
  (`POST /api/v1/tenant/role-scope-grants`, `PUT /api/v1/entity-scope-declarations/:entity_type`,
  `PUT /api/v1/tenant/scope-enforcement`), and no file under `web/src` names any of them: the
  administrator can only make a grant through the API. This is outside the outcome audited here
  (the outcome says how a scoped user sees data, not how the grant is made), so no slice is
  proposed for it; it is named so that the operator knows the price of slice S2.
- **The exam module declares no scope at all.** Its seventeen managed types are invisible to a
  scoped caller. Its routes are tenant-wide by `priv/modules/exam/access.json` and `docs/roles.md`
  says that a scoped candidate gets 403, so this is a deliberate state, not a defect; it is named
  because it is the reason the exam family is invisible under `on`.
- **`docs/bp/tenant-admin.json` carries the two rows of the feature with an empty `scenario`.**
  BP-TENANT-ADMIN-11 (the grants) and BP-TENANT-ADMIN-12 (the switch) are `implemented` but no
  UAT scenario plays them; BP-TENANT-ADMIN-36 (the security row of the switch) is `partial` with
  its automation `planned`.

## What this report does not claim

- It reads the code of the trunk, not a running QA instance: whether the QA deployment runs this
  trunk, and which tenant stores which mode, are the operator's facts, not ones this page can see.
  The statement that no tenant runs the enforcement rests on the product's own runbook, on the
  default of the column and on the team's QA onboarding step named above.
- It claims nothing about the parts of the outcome the platform has not built: no feature is
  proposed here that the outcome does not ask for. The missing screens (the grant, the
  declaration, the switch) are named as findings and get no slice.
- The status it proposes is a statement about the code of `8e39d680d`; the dashboard row itself is
  the team's to change, not this page's.
