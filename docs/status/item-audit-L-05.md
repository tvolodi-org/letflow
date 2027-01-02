# Item audit L-05: tenant custom fields and tenant-owned record types

Date: 2027-01-02 (UTC). Task: T-5701. Tree read: `origin/main` at `2b9ed01bd` (2027-01-02),
in the worktree of the task. Method: the code, the requirements register, the two decision
records, the business-process map and the web tree were read; nothing was run, no QA call was
made, no status was changed and no code was touched.

## 1. The item under audit

The dashboard row (`ROADMAP.md` of the portfolio, row L-05) reads:

| Id | Item | State | Open tasks |
|---|---|---|---|
| L-05 | Tenant custom fields and tenant-owned record types ("x_ extension layer") | slice I2 open | T-0866, T-0979, T-0980 |

The outcome under audit, in the user's words: **"A tenant can add its own fields to a record
type."**

Two decision records carry the item:

* `docs/migration/decisions/0067-tenant-x-extension-layer-over-module-entity-types.md` -- the
  custom-fields half (its requirement is REQ-550, slice 0 of the record);
* `docs/migration/decisions/0070-tenant-owned-record-types.md` -- the other half of the item
  name (its requirement is REQ-566, slice 0 of the record).

The dashboard state of the item is "designed". Section 4 says what the state really is.

## 2. The parts of the outcome

| Part of the outcome | State | Evidence | Why |
|---|---|---|---|
| The tenant declares a field on a module's record type: a name `x_...`, a spec, a position | built | `lib/letflow/entities/type_extensions.ex::create_extension_audited`, the route `POST /api/v1/entity-type-extensions` of `lib/letflow/routers/entity_type_extensions.ex`, the tenant table `priv/repo/migrations/20261027300001_create_entity_type_extensions.exs`, the schema `lib/letflow/entities/entity_type_extension.ex::Letflow.Entities.EntityTypeExtension` | merged in the pull request #3522 (REQ-609, slice I2) and in #3385 (REQ-576, slice I1); the row is in the tenant schema, the cap is `lib/letflow/entities/type_extensions.ex::max_per_type` |
| The tenant sees the fields it declared and retires one | built | `lib/letflow/entities/type_extensions.ex::list_extensions`, `lib/letflow/entities/type_extensions.ex::retire_extension_audited`, the routes `GET /api/v1/entity-type-extensions` and `DELETE /api/v1/entity-type-extensions/:id`; the audit entries are `entity_type_extension.create` and `entity_type_extension.retire` | a retired row stays and keeps its name; the list shows retired rows too |
| The declared field belongs to the record type: a record of that type carries a value for it and the server validates it | NOT built | `lib/letflow/entities/type_extensions.ex` says it in its own moduledoc: "nothing here changes how a record is validated or stored (that is slice I3)". The write path reads no extension row: `lib/letflow/entities/records.ex`, `lib/letflow/entities/record/validator.ex` and `lib/letflow/entities/definitions.ex` hold no reference to the extension table | nobody can fill a field the tenant added. The design of 2027-01-01 (`docs/design/x-values-on-module-managed-types.md`, section 1) states it: "0067 lets a tenant add `x_` fields to a module's entity type. Nobody can fill them." The after-merge review of 2027-01-01 (`docs/status/after-merge-review-t5649.md`) holds the same as finding F-550-1 (major) |
| The declared field is read back: on the record, in the definition, in a query | NOT built | the read of a definition (`lib/letflow/routers/entities.ex::render_get_definition`) carries no `extensions`; `lib/letflow/entities/query/allowlist.ex` knows no `x_` key; `lib/letflow/scripts/policy.ex` has no rule for it | slice I4 of decision 0067 is not built; the design of 2027-01-01 names it in its section 1 |
| The tenant does it from a screen | NOT built | the web tree holds no page for the layer: the string `entity-type-extensions` is in no file under `web/`; the generic records screen `web/src/pages/entities/EntityCrudPage.tsx` is wired for the exam types only (`web/src/modules/exam/BilimBagaEntityRoute.tsx`) and shows the records of a type, not the type | the only way to add a field today is an HTTP call. There is no screen for the record types themselves either: `web/src/api/entities.ts` only reads the active definition of a type, for the field metadata of a form |
| The field survives a module upgrade, and a module cannot declare an `x_` field of its own | NOT built | the upgrade plan (`lib/letflow/modules/upgrade_plan.ex::plan`) holds no `extension_conflict`; the catalog (`lib/letflow/modules/catalog.ex`) holds no `extensible` flag and no rule about `x_` keys | slices I5 and I6 of decision 0067 are not built; the design of 2027-01-01 names the catalog rule in its section 4 as something that "must ship before or with" the value path |

Two facts about the layer that the tables above do not show, because they are refusals and not
missing parts:

* the layer refuses a type of the tenant's own: `lib/letflow/entities/type_extensions.ex` answers
  the one not-found error for a definition without `managed_by`. So a tenant cannot add an `x_`
  field to its own record type -- it declares the fields of its own type when it creates the type
  (section 3);
* the tenant's own type has no route to add a field to it afterwards: the definitions API
  creates a type and activates it, it does not edit a draft
  (`lib/letflow/routers/entities.ex` has no update route for a definition), so a tenant that
  wants another field declares a new type.

## 3. The other half of the item name: tenant-owned record types

The item name names a second thing: a record type the tenant owns. Decision 0070 splits it into
four slices.

| Part | State | Evidence | Why |
|---|---|---|---|
| The tenant creates its own record type with its own named, typed fields | built (API only) | `lib/letflow/entities/definitions.ex::create_definition` (the owner `:tenant`), the routes `POST /api/v1/entities/definitions` and `POST /api/v1/entities/definitions/:name/activate` in `lib/letflow/routers/entities.ex`; the map row BP-DESIGNER-06 of `docs/bp/designer.json` reads "implemented" | a tenant type is not module-managed, so records of it are written through the ordinary record routes; no screen for it (the web tree reads definitions, it never writes one) |
| Only named users may write that type | built | slice A of decision 0070 (REQ-577): the tables `priv/repo/migrations/20261105100001_create_entity_type_write_access_tables.exs`, `lib/letflow/entities/write_access.ex::authorized?`, the route `POST /api/v1/entities/restrictions/import` with its `write_restrictions` and `write_grants` lists | the write gate refuses a type the caller may not write |
| The type carries a scope declaration of its own | built | slice B of decision 0070 (REQ-635): the table `priv/repo/migrations/20261105200001_create_entity_scope_declarations.exs` and the third source of `lib/letflow/entities/scope_declaration.ex` | a tenant type may declare the scope its records live in |
| The type may hold a module reference by id | built | slice C of decision 0070 (REQ-636): the manifest key `:reference_targets` and the core check on writes | a field may point at a record of a module type |
| The tenant gets a list, a form, a reference picker and a related list for its own type | NOT built | no requirement entry names it; no page under `web/` renders a tenant's own type; the generic records screen is wired for the exam types only | slice D of decision 0070 is not filed and not built; the map row that names the tenant's own types (`docs/bp/designer.customization.md`, the row "06-09 record types, records, import, saved views") lists only the API |

## 4. The true status of the item

**building.**

Why, in short:

* it is not "designed" any more: the definition side of the custom-fields half is merged code
  (`lib/letflow/routers/entity_type_extensions.ex` is mounted in
  `lib/letflow/plugs/api_pipeline.ex`, the permission `:EntitiesExtensionsManage` exists in
  `lib/letflow/api/authorization.ex`, and the map row BP-DESIGNER-06 of
  `docs/bp/designer.json` reads "implemented"), and
  three of the four slices of the tenant-owned half are merged too;
* it is not "on_qa": the merged code is on main, and main is deployed to QA by the auto-deploy
  (`.github/workflows/cd.yml` runs on a push to main), so the three routes are in the QA build
  unless a deploy is behind, and they answer for a TENANT_ADMIN. But a user cannot use the
  outcome there: the field the tenant adds cannot hold a value (section 2, third row), nothing
  reads it back (fourth row) and there is no screen (fifth row). The four UAT scenarios of the
  layer
  (`test/fixtures/uat/scenarios/tenant-administration/tenant-admin-60-...` up to `tenant-admin-63-...`)
  are not in any chain under `test/uat/chains/`, and their fixtures ("ext_module_item" and the
  other three record types) are created by no seed in this tree, so no run of the layer has
  happened on QA;
* it is not "accepted" and not "in_production": the two decision records are still PROPOSED with
  their sign-off pending ("SECURITY-REVIEWER: pending", "REVIEWER: pending" in the Sign-off
  sections of 0067 and 0070), and the after-merge review of 2027-01-01
  (`docs/status/after-merge-review-t5649.md`) records REQ-550 as REVIEWER FAIL, REQ-609 as
  SECURITY-REVIEWER FAIL and REQ-566 as open. No owner has accepted the item;
* the remaining work of the item is on the board, not in design: four tasks carry the `x_` values
  work (T-5692 to T-5695, section 5). What is still unqueued is the screen for the fields, the
  upgrade check of the layer and the web of the tenant's own type.

The state of the requirement register today: REQ-576 (slice I1) is `done`; REQ-550 (the record),
REQ-566 (the record), REQ-577 (slice A) and REQ-609 (slice I2) are `in_progress`; REQ-635
(slice B) and REQ-636 (slice C) are `done`. No requirement names slice I3, I4, I5, I6 or the
values route, and none names slice D of decision 0070.

## 5. The slices for the parts that are not built

Each part that is not built gets one slice below. A slice that needs a decision only the owner
can make, a new grant, a real key or money is marked **needs the owner** instead of buildable. A
slice that the board already carries names its task instead of asking for a new one.

| Slice | Part it delivers | Mark | Task that carries it |
|---|---|---|---|
| 5.1 | The value path (decision 0067 slices I3 and I2b) | needs the owner (a new grant and four owner choices) | T-5693 (I3) and T-5694 (I2b) |
| 5.2 | The read surface (decision 0067 slice I4) | buildable, after 5.1 | T-5695 |
| 5.3 | The screen | buildable, after a design record | none -- left over |
| 5.4 | The catalog rule (decision 0067 slice I6) | buildable | T-5692 (running) |
| 5.5 | The upgrade check (decision 0067 slice I5) | buildable | none -- left over |
| 5.6 | The tenant's own type in the web (decision 0070 slice D) | buildable | none -- left over |

The board state was read on 2027-01-02 from the task table of the team repository. Four tasks
carry the `x_` values work of the item: T-5692 ("REQ-550 x_ values 1 of 4 -- the catalog extensible
flag and the x_ key rule (slice I6)", running), T-5693 ("x_ values 2 of 4 -- module writes keep
stored x_ values (slice I3)"), T-5694 ("x_ values 3 of 4 -- the values route and
EntitiesExtensionValuesWrite (slice I2b)") and T-5695 ("x_ values 4 of 4 -- the read surface with
redaction (slice I4)"). They are named here so that the report does not queue the same work
twice. The three slices that no task carries are marked "left over" below.

### 5.1 The value path -- decision 0067 slices I3 and I2b -- **needs the owner**

* **Title.** Tenant `x_` values on a module-owned record: one write path that changes `x_` keys
  and nothing else, and the merge of the tenant's fields into the record validation.
* **Acceptance criteria.**
  1. A holder of the write permission writes an `x_` value on an existing record of a
     module-owned type; the module's own keys are taken from the stored record and cannot be
     changed through that route.
  2. The `x_` portion alone is validated against the field's own spec (type, required, min, max,
     enum, non-negative); a value that does not validate is refused with a typed answer that
     names no submitted value, and a required field with a default gets the default at write
     time.
  3. A module write (create, update, delete, a handler write, an import) neither destroys nor
     blocks a stored `x_` value: the values are taken from the locked row inside the write
     transaction, so a module write committed between two reads does not lose them.
  4. A client that sends back the whole stored document does not change an `x_` value and is not
     refused; a module import refuses an `x_` column by name.
  5. Another tenant's record, an out-of-scope record and an unknown record answer the same bytes
     (INV-1, INV-5, INV-10); a role without the permission answers the same 403 on every route
     of the slice; a restricted value is neither returned nor lost (INV-2).
  6. Every row of the refusal table of the design of 2027-01-01 has one test, and the byte cap
     of the `x_` portion is checked before any per-character work.
* **What it needs.** **Needs the owner:** a new grant. The design names a new tenant permission
  for filling the values and asks who holds it (choice C1 of its section 9: TENANT_ADMIN only,
  assignable to tenant-defined roles, or whoever may write the module's records); the same
  section asks three more questions the slice cannot answer alone (are values frozen on a posted
  record, C2; whether an `x_` column in an import is refused, C3; the byte cap of the `x_`
  portion, C4). It also needs the design of 2027-01-01 signed, a requirement entry (none exists)
  and the record 0067 amended (its D1 step 1, its D2 merge sites and its D3).

Carried by: T-5693 (slice I3, "module writes keep stored x_ values") and T-5694 (slice I2b, "the
values route and EntitiesExtensionValuesWrite"). The owner choices of the design's section 9 are
still open; T-5694 takes the new permission without a written answer from the owner.

### 5.2 The read surface -- decision 0067 slice I4 -- buildable, after 5.1

* **Title.** The read surface of the tenant `x_` layer: the definition's `extensions`, the query
  allow-list and the script policy.
* **Acceptance criteria.**
  1. The reads of a definition (`GET /api/v1/entities/definitions/active/:name`, the read by id
     and the list) carry the tenant's active `x_` fields of that type under `extensions`, in the
     position order, with the retired ones marked retired.
  2. A record read of a module-owned type carries the stored `x_` values, redacted exactly like
     any other restricted field (INV-2); a caller who may not read a value never sees it and
     never loses it on a write.
  3. The query allow-list (`lib/letflow/entities/query/allowlist.ex`) accepts an `x_` key of the
     caller's own type and refuses a key of another type and a module key as it does today.
  4. The script policy (`lib/letflow/scripts/policy.ex`) reads the `x_` fields of the types it
     may read.
  5. One test per row; the redaction test is the INV-2 proof the slice owes.
* **What it needs.** slice 5.1 (there must be values to read), and the read rules of the record
  0067 D5, which are already written.

Carried by: T-5695 ("x_ values 4 of 4 -- the read surface with redaction"). This slice is not
left over; the board task is the one to follow.

### 5.3 The screen -- buildable, after a design record

* **Title.** A screen where a tenant administrator adds, lists and retires the `x_` fields of a
  record type.
* **Acceptance criteria.**
  1. A page of the administrator area lists the record types of the tenant and the `x_` fields of
     the chosen one; the administrator adds a field (name, type, required, default, enum
     values) and retires one, through the routes that exist today
     (`lib/letflow/routers/entity_type_extensions.ex`).
  2. Every refusal of the API is shown at the field that caused it (the name, the spec, the cap
     of fifty fields per type), in English, Russian and Kazakh.
  3. The page is in the menu or on the documented list of navigation exceptions, and the
     permission `:EntitiesExtensionsManage` hides the actions for a caller without it.
  4. A component test per state (loading, empty, load error, refusal, long field names) and the
     capture matrix of the design system.
* **What it needs.** a design record first (the design system rules of the product), and the
  screen that fills the values is a separate slice: the design of 2027-01-01 states that it is
  not designed there, and it needs slice 5.1 to have something to fill.

Left over: L-05-S3 -- a screen where a tenant administrator adds, lists and retires the `x_`
fields of a record type.

### 5.4 The catalog rule -- decision 0067 slice I6 -- buildable

* **Title.** The catalog rule of the `x_` layer: a module may not declare an `x_` field, and a
  module can keep its internal types out of the layer.
* **Acceptance criteria.**
  1. The catalog validation (`lib/letflow/modules/catalog.ex`) refuses a module definition that
     declares a field whose name starts with `x_`, with a typed error that names the module and
     the field.
  2. A module's catalog entry can carry `extensible: false`; a type of such a module is refused
     by the extension route with the one not-found answer (INV-5), and a type of a module without
     the flag stays extensible.
  3. Every module marks its internal types (its marks, its signatures, its event logs, its
     snapshots); the list per module is named in the change.
  4. The catalog and pack goldens are regenerated and the catalog test and the module
     registration test run green.
* **What it needs.** the opt-out default of the open point OP-1 of the record 0067 (the
  recommendation; the owner may veto) and the list of internal types from the module owners.

Carried by: T-5692 ("REQ-550 x_ values 1 of 4 -- the catalog extensible flag and the x_ key rule
(slice I6)"), which is running. This slice is not left over; the board task is the one to follow.

### 5.5 The upgrade check -- decision 0067 slice I5 -- buildable

* **Title.** The upgrade plan of the `x_` layer: a module upgrade never overwrites a tenant's
  field.
* **Acceptance criteria.**
  1. The upgrade plan of a module whose new version declares a field with the name of one of the
     tenant's `x_` fields reports `extension_conflict` and refuses the plan; the tenant's field
     and its values stay as they are.
  2. The plan warns about a module type that becomes extensible when it was not, and about a
     module that removes an `x_` field of its own.
  3. One test with a real upgrade of a test module: the tenant's field and its values survive it.
* **What it needs.** the upgrade implementation the plan reads
  (`lib/letflow/modules/upgrade_plan.ex::plan` and the writer of
  `lib/letflow/module_upgrade/writer.ex`).

Left over: L-05-S5 -- the upgrade plan check of the `x_` layer: a module upgrade never overwrites
a tenant's field (decision 0067 slice I5).

### 5.6 The tenant's own type in the web -- decision 0070 slice D -- buildable

* **Title.** A list, a form, a reference picker and a related list for the tenant's own record
  types.
* **Acceptance criteria.**
  1. A type of the tenant's own appears with a list screen and a form built from its own fields,
     rendered by the generic records screen of the product and not by a screen written for one
     type.
  2. A field that references another type offers a picker that returns only records the caller
     may read, and a related list that honours the scope of the record.
  3. The list and the form are in English, Russian and Kazakh, and a record of the tenant's own
     type is reachable from the menu.
  4. A component test per screen and the capture matrix of the design system.
* **What it needs.** a design record first; the three backend slices it stands on (REQ-577,
  REQ-635, REQ-636) are merged.

Left over: L-05-S6 -- a list, a form, a reference picker and a related list for the tenant's own
record types (decision 0070 slice D).

## 6. What this report did not check

* nothing was run: no test, no build, no QA call, no screenshot;
* the state of the QA build was not read from the deployment; the report says that main is
  deployed to QA, not that a given QA build carries the routes;
* the four UAT scenario files of the layer were read as files; no run of them was attempted;
* the decision records 0067 and 0070 were read as documents; the review verdicts quoted here
  are the ones the after-merge review of 2027-01-01 recorded, not a new review.

## 7. How the facts above were read

    git rev-parse origin/main
    grep -rn "entity_type_extensions\|TypeExtensions\|EntityTypeExtension" lib/ priv/ web/src/ test/
    grep -rn "entity-type-extensions\|entityTypeExtension" web/ --include=*.ts --include=*.tsx
    grep -rn "TypeExtensions\|entity_type_extension" lib/letflow/entities/records.ex \
        lib/letflow/entities/record/validator.ex lib/letflow/entities/definitions.ex
    grep -rn "extension_conflict" lib/ priv/
    grep -rn "extensible" lib/ priv/modules/
    git log --oneline -- lib/letflow/routers/entity_type_extensions.ex \
        priv/repo/migrations/20261027300001_create_entity_type_extensions.exs
